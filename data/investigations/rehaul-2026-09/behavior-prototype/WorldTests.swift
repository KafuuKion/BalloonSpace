import Foundation
import Accelerate

// Decision 272 world-contact math gates W1-W38, phase 3 batch P3-0 gates W39-W45, the perf-opt batch gates W46-W51, the
// phase 3 batch P3-B hand gates G1-G9, the phase 3 batch P3-A friction gates W52-W61, the phase 3 batch P3-C1 layer and
// pair-state gates C1-C3, C7-C12, the phase 3 batch P3-D1 gas gates GS1a-GS17, the integration gates W62-W67 of
// P3-A, P3-C1 and P3-D1, the boundary drag gates BM1-BM23 (docs/handoff/v2-boundary-drag-design-2026-09-24.md; BM10
// belongs to the D-3 batch), the integration gates W68-W72 of the boundary drag with P3-A, P3-C1 and P3-D1, and the
// Newton outer cap gates NB1-NB6 (docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 5.1), and the phase 3 batch
// P3-H retreat gates H2, HD1-HD6 and the separation gates C13-C16 (phase3-p3h-retreat-2026-09-25/README.md).
// Build (from behavior-prototype):
// swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift WorldTests.swift \
//   probe/AssetAdapter.swift probe/Metrics.swift candidate-local-inflation/CandidateLocalInflationAdapter.swift \
//   candidate-shared-inflation-reference/SharedInflationAdapter.swift -o world-tests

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

private func expectNear(_ actual: Double, _ expected: Double, tolerance: Double, _ message: String) throws {
    try expect(abs(actual - expected) <= tolerance, "\(message): actual=\(actual), expected=\(expected), tolerance=\(tolerance)")
}

private func relative(_ difference: Double, _ scale: Double) -> Double { scale > 0.0 ? difference / scale : difference }

private enum Paths {
    static let prototype = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    static let root = prototype.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let assets = root.appendingPathComponent("Resources/meshes")
    static let notesMass = prototype.appendingPathComponent("physics-1x-mass-drag-audit/notes-normal-asset-values.json")
    /// SSF-Q67 assets (Q67 neck term, deflated rest lengths, Q68 fraction), ssf-q67-2026-09-25/assets; GS6 and GS7 only.
    static let q67Assets = prototype.appendingPathComponent("ssf-q67-2026-09-25/assets")
    /// Q68 limit stretch fraction the SSF-Q67 assets were generated with (ssf-q67-2026-09-25/README.md).
    static let q67LambdaFraction = 0.995
}

private func loadAsset(_ name: String, from directory: URL = Paths.assets) throws -> ProbeAsset {
    try AssetAdapter.load(directory.appendingPathComponent("\(name).balloonmesh"))
}

private struct LCG {
    var state: UInt64
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11) / Double(1 << 53)
    }
}

private let hContact = SelfContactBarrier.activationDistance

// MARK: Fixtures

/// Face-only 271 construction of a real asset: shared inflation reference, knot distance rows only, normal material state.
private func assetKernel(
    _ asset: ProbeAsset, positions: [Vec2]? = nil, velocity: Vec2 = .zero, totalMass: Double? = nil,
    airDrag: Double = 0.0, tau: Double = 0.04, muScale: Double = 1.0, fixed: [Int] = []
) throws -> Kernel {
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    if muScale != 1.0 {
        reference.triangleConstraints = try reference.triangleConstraints.map {
            try TriangleShapeConstraint(i0: $0.i0, i1: $0.i1, i2: $0.i2, referencePositions: asset.materialNormal, shearModulusMu2D: $0.shearModulusMu2D * muScale)
        }
    }
    var state = asset.makeMaterialState(frame: .normal)
    if let positions { state.positions = positions; state.previousPositions = positions }
    if let totalMass {
        let latexMass = asset.materialMasses.reduce(0.0, +)
        for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / totalMass }
    }
    state.velocities = Array(repeating: velocity, count: state.positions.count)
    for vertex in fixed { state.inverseMasses[vertex] = 0.0 }
    return try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau))
}

/// Star polygon triangulated as a fan from `center` (appended as the last particle); rest = current positions.
private func fanKernel(
    boundary: [Vec2], center: Vec2, mu: Double = 1.0, mass: Double = 1e-9, velocities: [Vec2]? = nil,
    fixed: Set<Int> = [], airDrag: Double = 0.0, tau: Double = 0.0, rest: [Vec2]? = nil, fillScale: (deflated: Double, max: Double) = (1.0, 1.0)
) throws -> Kernel {
    let positions = boundary + [center]
    let restPositions = rest ?? positions
    let c = boundary.count
    let triangles = try (0..<c).map { i in
        try TriangleShapeConstraint(i0: i, i1: (i + 1) % c, i2: c, referencePositions: restPositions, shearModulusMu2D: mu)
    }
    let area = Geometry.signedArea(positions: restPositions, indices: Array(0..<c))
    let reference = ReferenceShape(
        restPositions: restPositions, rings: [Ring(indices: Array(0..<c), role: .outer)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: abs(area) * fillScale.deflated, normalArea: abs(area), maxArea: abs(area) * fillScale.max),
        neck: nil, triangleConstraints: triangles
    )
    let inverseMasses = positions.indices.map { fixed.contains($0) ? 0.0 : 1.0 / mass }
    return try Kernel(
        state: ParticleState(positions: positions, velocities: velocities ?? Array(repeating: .zero, count: positions.count), inverseMasses: inverseMasses),
        reference: reference,
        parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: tau)
    )
}

/// Annulus body: outer and hole rings of `count` vertices, triangulated as a quad strip.
private func annulusKernel(center: Vec2, outerRadius: Double, innerRadius: Double, count: Int, mu: Double = 1.0) throws -> Kernel {
    var positions: [Vec2] = []
    for k in 0..<count {
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        positions.append(center + Vec2(x: cos(angle), y: sin(angle)) * outerRadius)
    }
    for k in 0..<count {
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        positions.append(center + Vec2(x: cos(angle), y: sin(angle)) * innerRadius)
    }
    var triangles: [TriangleShapeConstraint] = []
    for k in 0..<count {
        let o0 = k, o1 = (k + 1) % count, i0 = count + k, i1 = count + (k + 1) % count
        triangles.append(try TriangleShapeConstraint(i0: o0, i1: o1, i2: i1, referencePositions: positions, shearModulusMu2D: mu))
        triangles.append(try TriangleShapeConstraint(i0: o0, i1: i1, i2: i0, referencePositions: positions, shearModulusMu2D: mu))
    }
    let area = Geometry.netArea(positions: positions, rings: [Ring(indices: Array(0..<count), role: .outer), Ring(indices: Array(count..<(2 * count)), role: .hole)])
    let reference = ReferenceShape(
        restPositions: positions,
        rings: [Ring(indices: Array(0..<count), role: .outer), Ring(indices: Array(count..<(2 * count)), role: .hole)],
        distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: triangles
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1e3, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0)
    )
}

private func circle(center: Vec2, radius: Double, count: Int) -> [Vec2] {
    (0..<count).map { k in
        let angle = 2.0 * Double.pi * Double(k) / Double(count)
        return center + Vec2(x: cos(angle), y: sin(angle)) * radius
    }
}

/// Decision 266 concave notch (KernelTests Schur fixture): vertex 5 sits 0.5h above the V vertex 1; a floating triangle
/// carries the material modulus.
private func notchPositions(offset: Vec2 = .zero) -> [Vec2] {
    let boundary = [
        Vec2(x: -1, y: 1), Vec2(x: 0, y: 0), Vec2(x: 1, y: 1), Vec2(x: 4, y: 4),
        Vec2(x: 4, y: 8), Vec2(x: 0, y: 0.5), Vec2(x: -4, y: 8), Vec2(x: -4, y: 4),
    ].map { $0 * hContact + offset }
    return boundary + [Vec2(x: 2e-4, y: 2e-4), Vec2(x: 3e-4, y: 2e-4), Vec2(x: 2e-4, y: 3e-4)].map { $0 + offset }
}

private func notchKernel(offset: Vec2 = .zero, velocities: [Vec2]? = nil, mass: Double = 1e-9, areaCoupling: Bool = false) throws -> Kernel {
    let positions = notchPositions(offset: offset)
    let ring = Ring(indices: Array(0..<8), role: .outer)
    let shape = try TriangleShapeConstraint(i0: 8, i1: 9, i2: 10, referencePositions: positions, shearModulusMu2D: 1.0)
    let area = Geometry.netArea(positions: positions, rings: [ring])
    let reference = ReferenceShape(
        restPositions: positions, rings: [ring], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: [shape]
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: velocities ?? Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: areaCoupling ? 1e-12 : 0.0, materialRelaxationTime: areaCoupling ? 0.04 : 0.0)
    )
}

private func denseSolve(_ matrix: [[Double]], _ rhs: [Double]) -> [Double] {
    var a = matrix
    var b = rhs
    let n = b.count
    for pivot in 0..<n {
        let largest = (pivot..<n).max { abs(a[$0][pivot]) < abs(a[$1][pivot]) }!
        a.swapAt(pivot, largest)
        b.swapAt(pivot, largest)
        for row in (pivot + 1)..<n {
            let factor = a[row][pivot] / a[pivot][pivot]
            if factor == 0.0 { continue }
            for column in pivot..<n { a[row][column] -= factor * a[pivot][column] }
            b[row] -= factor * b[pivot]
        }
    }
    var x = Array(repeating: 0.0, count: n)
    for row in (0..<n).reversed() {
        var value = b[row]
        for column in (row + 1)..<n { value -= a[row][column] * x[column] }
        x[row] = value / a[row][row]
    }
    return x
}

/// Cyclic two-sided Jacobi, independent of the kernel's largest-pivot Jacobi; returns eigenvalues and column vectors.
private func symmetricEigen(_ matrix: [[Double]]) -> (values: [Double], vectors: [[Double]]) {
    let n = matrix.count
    var a = matrix
    var v = (0..<n).map { row in (0..<n).map { row == $0 ? 1.0 : 0.0 } }
    let scale = matrix.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) }
    for _ in 0..<200 {
        var off = 0.0
        for p in 0..<n { for q in (p + 1)..<n { off = max(off, abs(a[p][q])) } }
        if off <= 1e-15 * scale { break }
        for p in 0..<n {
            for q in (p + 1)..<n where a[p][q] != 0.0 {
                let theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
                let t = (theta >= 0.0 ? 1.0 : -1.0) / (abs(theta) + sqrt(theta * theta + 1.0))
                let c = 1.0 / sqrt(t * t + 1.0)
                let s = t * c
                for k in 0..<n {
                    let kp = a[k][p], kq = a[k][q]
                    a[k][p] = c * kp - s * kq
                    a[k][q] = s * kp + c * kq
                }
                for k in 0..<n {
                    let pk = a[p][k], qk = a[q][k]
                    a[p][k] = c * pk - s * qk
                    a[q][k] = s * pk + c * qk
                }
                for k in 0..<n {
                    let kp = v[k][p], kq = v[k][q]
                    v[k][p] = c * kp - s * kq
                    v[k][q] = s * kp + c * kq
                }
            }
        }
    }
    return ((0..<n).map { a[$0][$0] }, v)
}

private func psdProjection(_ matrix: [[Double]]) -> [[Double]] {
    let n = matrix.count
    let spectrum = symmetricEigen(matrix)
    let magnitude = spectrum.values.reduce(0.0) { max($0, abs($1)) }
    var result = Array(repeating: Array(repeating: 0.0, count: n), count: n)
    for column in 0..<n where spectrum.values[column] > 1e-12 * magnitude {
        for i in 0..<n { for j in 0..<n { result[i][j] += spectrum.values[column] * spectrum.vectors[i][column] * spectrum.vectors[j][column] } }
    }
    return result
}

/// Dense PSD matrix Sum_r s_r v_r v_r^T of contact spectral rows, restricted to `dofs`.
private func rowMatrix(_ rows: [BoundaryIntegratedSpectralRow], dofs: [Int]) -> [[Double]] {
    let local = Dictionary(uniqueKeysWithValues: dofs.enumerated().map { ($0.element, $0.offset) })
    var result = Array(repeating: Array(repeating: 0.0, count: dofs.count), count: dofs.count)
    for row in rows {
        for (i, di) in row.dofs.enumerated() {
            guard let a = local[di] else { continue }
            for (j, dj) in row.dofs.enumerated() {
                guard let b = local[dj] else { continue }
                result[a][b] += row.secondDerivative * row.values[i] * row.values[j]
            }
        }
    }
    return result
}

private func maxAbs(_ matrix: [[Double]]) -> Double { matrix.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) } }
private func maxAbsDifference(_ a: [[Double]], _ b: [[Double]]) -> Double {
    zip(a.flatMap { $0 }, b.flatMap { $0 }).reduce(0.0) { max($0, abs($1.0 - $1.1)) }
}

private func reconstructGradient(_ contribution: BoundaryIntegratedContribution) -> [Double] {
    var result = contribution.baseGradient
    for row in contribution.rows {
        for (local, dof) in row.dofs.enumerated() { result[dof] += row.firstDerivative * row.values[local] }
    }
    return result
}

/// Two real round bodies: B is A shifted right by its width plus 4 mm and up by 3.1 mm; the facing boundary vertices
/// within 20 mm of the midline are flattened onto two parallel vertical lines with pseudo-random gaps so that every
/// flattened vertex is within h of the other body. Only the contact functions are evaluated on this configuration.
private func flattenedRoundPatch(_ asset: ProbeAsset, seed: UInt64 = 7) -> (a: [Vec2], b: [Vec2]) {
    let base = asset.materialNormal
    let outer = asset.rings[0].indices
    let maxX = outer.map { base[$0].x }.max()!
    let minX = outer.map { base[$0].x }.min()!
    let shift = Vec2(x: maxX - minX + 0.004, y: 0.0031)
    var a = base
    var b = base.map { $0 + shift }
    let midline = maxX + 0.002
    var random = LCG(state: seed)
    for vertex in outer {
        if a[vertex].x > midline - 0.02 { a[vertex].x = midline - hContact * (0.1 + 0.35 * random.next()) }
        if b[vertex].x < midline + 0.02 { b[vertex].x = midline + hContact * (0.1 + 0.35 * random.next()) }
    }
    return (a, b)
}

private func notesMassInput() throws -> (totalMass: Double, airDrag: Double) {
    let input = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.notesMass)) as! [String: Any]
    let totalMass = (input["standard_inertial_mass_total_kg"] as! NSNumber).doubleValue
    let normalArea = (input["normal_net_area_m2"] as! NSNumber).doubleValue
    let airDrag = 0.5 * (input["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * normalArea
    return (totalMass, airDrag)
}

// MARK: W1 single-body World equals Kernel

private func compareBitwise(_ kernel: Kernel, _ world: World, label: String, substep: Int) throws -> Double {
    let a = kernel.state
    let b = world.bodies[0].kernel.state
    var maxDifference = 0.0
    var mismatches = 0
    for index in a.positions.indices {
        if a.positions[index] != b.positions[index] || a.velocities[index] != b.velocities[index] { mismatches += 1 }
        maxDifference = max(maxDifference, (a.positions[index] - b.positions[index]).length, (a.velocities[index] - b.velocities[index]).length)
    }
    try expect(mismatches == 0, "\(label) substep \(substep): \(mismatches) particles differ, max difference \(maxDifference)")
    return maxDifference
}

private func testW1SingleBodyWorldMatchesKernel() throws {
    // Every Kernel step takes the World's Newton outer cap C (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md
    // 4.2 and 5.2): the notch's first substep converges in more than 8 outer iterations, where the Kernel's default 8 would
    // stop and commit; with C every notch substep must converge in the Kernel too.
    // (i) concave notch with active boundary-integrated self contact, CCD-limited steps.
    var random = LCG(state: 3)
    var velocities = (0..<11).map { _ in Vec2(x: (random.next() - 0.5) * 2e-4, y: (random.next() - 0.5) * 2e-4) }
    velocities[5] = Vec2(x: 0.0, y: -1.5e-3)
    var kernelA = try notchKernel(velocities: velocities)
    var worldA = try World(bodies: [kernelA], configuration: WorldConfiguration(boundaryDrag: .decision270, areaCoupling: .localCells, shapeEnergy: .scaleInvariantShear, newtonStart: .committedStart))
    var notchReasons: [String] = []
    var notchSelfRows = 0
    var notchMaxOuter = 0
    for substep in 0..<6 {
        let k = try kernelA.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: Vec2(x: 0.0, y: -0.01), areaCoupling: .localCells, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .scaleInvariantShear, outerIterationCap: worldA.configuration.outerIterationCap)
        let w = worldA.step(dt: 1.0 / 240.0, substeps: 1, gravity: Vec2(x: 0.0, y: -0.01))
        try expect(k.failure == nil && k.stopReason == .converged, "notch kernel substep \(substep) stopped \(k.stopReason)")
        try expect(w.stopReason.isSuccess, "notch world substep \(substep) stopped \(w.stopReason)")
        notchReasons.append(k.stopReason.rawValue)
        notchMaxOuter = max(notchMaxOuter, k.outerDiagnostics.count)
        notchSelfRows = max(notchSelfRows, w.segments.last!.outer.map(\.selfRows).max() ?? 0)
        _ = try compareBitwise(kernelA, worldA, label: "notch", substep: substep)
    }
    try expect(notchSelfRows > 0, "notch fixture must exercise active self-contact rows")

    // (ii) fan square: shared cavity, drag, tau, gravity, one fixed vertex, moving grab.
    var square: [Vec2] = []
    for side in 0..<4 {
        let corners = [Vec2(x: 0, y: 0), Vec2(x: 0.1, y: 0), Vec2(x: 0.1, y: 0.1), Vec2(x: 0, y: 0.1)]
        let a = corners[side], b = corners[(side + 1) % 4]
        for j in 0..<3 { square.append(a + (b - a) * (Double(j) / 3.0)) }
    }
    let fanVelocities = (0..<13).map { i in Vec2(x: 0.05 * sin(Double(i)), y: 0.05 * cos(Double(i))) }
    var kernelB = try fanKernel(boundary: square, center: Vec2(x: 0.05, y: 0.05), mu: 60.0, mass: 1e-3, velocities: fanVelocities, fixed: [0], airDrag: 2e-3, tau: 0.04)
    kernelB.setGrab(GrabConstraint(vertex: 6, target: Vec2(x: 0.12, y: 0.11)))
    var worldB = try World(bodies: [kernelB], configuration: WorldConfiguration(boundaryDrag: .decision270, newtonStart: .committedStart, inputHoldMode: true))
    for frame in 0..<3 {
        let target = Vec2(x: 0.1 + 0.01 * Double(frame + 1), y: 0.1 + 0.005 * Double(frame + 1))
        kernelB.setGrab(GrabConstraint(vertex: 6, target: target))
        worldB.setGrab(GrabConstraint(vertex: 6, target: target), body: 0)
        let k = try kernelB.stepGlobalMaterialExperiment(dt: 1.0 / 120.0, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81), areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant, outerIterationCap: worldB.configuration.outerIterationCap)
        let w = worldB.step(dt: 1.0 / 120.0, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81))
        try expect(k.failure == nil && w.stopReason.isSuccess, "fan frame \(frame): kernel \(k.stopReason) world \(w.stopReason)")
        _ = try compareBitwise(kernelB, worldB, label: "fan", substep: frame)
    }

    // (iii) real notes normal with the decision 271 fixed supports, moving grab, measured mass and air drag.
    let asset = try loadAsset("notes")
    let mass = try notesMassInput()
    let nearHead = Array(77...91)
    let farHead = Array(27...41)
    let nearCenter = nearHead.map { asset.normal[$0] }.reduce(.zero, +) / Double(nearHead.count)
    let grabVertex = farHead.max { ProbeGeometry.distance(asset.normal[$0], nearCenter) < ProbeGeometry.distance(asset.normal[$1], nearCenter) }!
    let supportVertex = nearHead.min { asset.normal[$0].x < asset.normal[$1].x }!
    let supportNeighbor = [((supportVertex - 1) + asset.raw.vertexCount) % asset.raw.vertexCount, (supportVertex + 1) % asset.raw.vertexCount]
        .filter { nearHead.contains($0) }
        .min { ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$0]) < ProbeGeometry.distance(asset.normal[supportVertex], asset.normal[$1]) }!
    try expect([supportVertex, supportNeighbor] == [84, 83], "notes supports must match decision 271")
    let grabStart = asset.normal[grabVertex]
    let direction = (nearCenter - grabStart) / (nearCenter - grabStart).length
    var kernelC = try assetKernel(asset, totalMass: mass.totalMass, airDrag: mass.airDrag, fixed: [84, 83])
    var worldC = try World(bodies: [kernelC], configuration: WorldConfiguration(boundaryDrag: .decision270, newtonStart: .committedStart, inputHoldMode: true))
    var controlC = kernelC
    var notesSubsteps = 0
    var notesOuter = 0
    for frame in 1...6 {
        let grab = GrabConstraint(vertex: grabVertex, target: grabStart + direction * (0.2 * Double(frame) / 24.0))
        kernelC.setFill(0.5)
        kernelC.setGrab(grab)
        worldC.setFill(0.5, body: 0)
        worldC.setGrab(grab, body: 0)
        for _ in 0..<2 {
            let k = try kernelC.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: .zero, areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant, outerIterationCap: worldC.configuration.outerIterationCap)
            let w = worldC.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
            controlC.setFill(0.5)
            controlC.setGrab(grab)
            _ = try controlC.stepGlobalMaterialExperiment(dt: 1.0 / 240.0, substeps: 1, gravity: .zero, areaCoupling: .sharedCavity, selfContact: .boundaryIntegratedBarrier, shapeEnergy: .compressionResistant, outerIterationCap: worldC.configuration.outerIterationCap)
            try expect(zip(controlC.state.positions, kernelC.state.positions).allSatisfy { $0 == $1 }, "Kernel must be bitwise reproducible against its own copy (threading control)")
            try expect(k.failure == nil && w.stopReason.isSuccess, "notes frame \(frame): kernel \(k.stopReason) world \(w.stopReason)")
            notesOuter += k.outerDiagnostics.count
            notesSubsteps += 1
            _ = try compareBitwise(kernelC, worldC, label: "notes", substep: notesSubsteps)
        }
    }
    print("W1 cap=\(worldA.configuration.outerIterationCap) notch substeps=6 stop=\(notchReasons) maxOuter=\(notchMaxOuter) maxSelfRows=\(notchSelfRows) bitwise=true; fan substeps=6 bitwise=true; notes substeps=\(notesSubsteps) outer=\(notesOuter) grab=\(grabVertex) supports=[84,83] bitwise=true")
}

// MARK: W2 generalized contact equals the verbatim legacy evaluate

private struct ContactCase {
    let name: String
    let positions: [Vec2]
    let rest: [Vec2]
    let rings: [Ring]
    let dofByParticle: [Int]
    let dofCount: Int
    let multiGroup: Bool
}

private func outwardNormal(_ positions: [Vec2], ring: [Int], edge: Int, orientation: Double) -> Vec2 {
    let a = positions[ring[edge]]
    let b = positions[ring[(edge + 1) % ring.count]]
    let t = (b - a) / (b - a).length
    return Vec2(x: t.y, y: -t.x) * orientation
}

private func nearContactCases() throws -> [ContactCase] {
    var cases: [ContactCase] = []
    for name in ["round", "treble", "notes"] {
        let asset = try loadAsset(name)
        let rest = asset.materialNormal
        let rings = asset.rings.map { Ring(indices: $0.indices, role: $0.kind == "hole" ? .hole : .outer) }
        let outer = rings[0].indices
        let orientation = Geometry.signedArea(positions: rest, indices: outer) >= 0.0 ? 1.0 : -1.0
        var p = rest
        let n = outer.count
        // PE: vertex 5 placed 0.4h outside edge (40,41) midpoint.
        let e = 40
        let mid = (p[outer[e]] + p[outer[e + 1]]) * 0.5
        p[outer[5]] = mid + outwardNormal(p, ring: outer, edge: e, orientation: orientation) * (0.4 * hContact)
        // PE+PE-PP from inside a convex target vertex (concave from the query side).
        let v = outer[60]
        let inward = -(outwardNormal(p, ring: outer, edge: 59, orientation: orientation) + outwardNormal(p, ring: outer, edge: 60, orientation: orientation))
        p[outer[15]] = p[v] + inward / inward.length * (0.5 * hContact)
        // Collinear target: vertex 71 moved onto chord 70-72; query near it with a tangential offset.
        p[outer[71]] = (p[outer[70]] + p[outer[72]]) * 0.5
        let chord = (p[outer[72]] - p[outer[70]]) / (p[outer[72]] - p[outer[70]]).length
        p[outer[25]] = p[outer[71]] + Vec2(x: chord.y, y: -chord.x) * (orientation * 0.3 * hContact) + chord * (0.2 * hContact)
        // Near-zero gap query.
        let e2 = 50
        let mid2 = (p[outer[e2]] * 0.3 + p[outer[e2 + 1]] * 0.7)
        p[outer[33]] = mid2 + outwardNormal(p, ring: outer, edge: e2, orientation: orientation) * (0.05 * hContact)
        var holeNote = ""
        if rings.count > 1 {
            let hole = rings[1].indices
            let holeOrientation = Geometry.signedArea(positions: rest, indices: hole) >= 0.0 ? 1.0 : -1.0
            // Outer vertex near a hole edge (inside the hole), and a hole vertex near a non-adjacent hole vertex.
            let hm = (p[hole[10]] + p[hole[11]]) * 0.5
            p[outer[80]] = hm + outwardNormal(p, ring: hole, edge: 10, orientation: -holeOrientation) * (0.45 * hContact)
            let hv = hole[30]
            let holeInward = outwardNormal(p, ring: hole, edge: 29, orientation: holeOrientation) + outwardNormal(p, ring: hole, edge: 30, orientation: holeOrientation)
            p[hole[20]] = p[hv] + holeInward / holeInward.length * (0.6 * hContact)
            holeNote = "hole"
        }
        let allFree = p.indices.map { 2 * $0 }
        cases.append(ContactCase(name: "\(name)-single-group\(holeNote)", positions: p, rest: rest, rings: rings, dofByParticle: allFree, dofCount: 2 * p.count, multiGroup: false))
        var partlyFixed = Array(repeating: -1, count: p.count)
        var next = 0
        for particle in p.indices where particle % 7 != 3 {
            partlyFixed[particle] = next
            next += 2
        }
        cases.append(ContactCase(name: "\(name)-fixed-dofs", positions: p, rest: rest, rings: rings, dofByParticle: partlyFixed, dofCount: next, multiGroup: false))
        // Two groups for one source: vertex 88 moved to the far side of source 44 placed near edge (84,85).
        var q = p
        let e3 = 84
        let mid3 = (q[outer[e3]] + q[outer[(e3 + 1) % n]]) * 0.5
        let normal3 = outwardNormal(q, ring: outer, edge: e3, orientation: orientation)
        q[outer[44]] = mid3 + normal3 * (0.4 * hContact)
        q[outer[90]] = q[outer[44]] + normal3 * (0.6 * hContact)
        cases.append(ContactCase(name: "\(name)-two-groups", positions: q, rest: rest, rings: rings, dofByParticle: allFree, dofCount: 2 * q.count, multiGroup: true))
    }
    return cases
}

private func rowsEqual(_ a: BoundaryIntegratedSpectralRow, _ b: BoundaryIntegratedSpectralRow) -> Bool {
    a.secondDerivative == b.secondDerivative && a.firstDerivative == b.firstDerivative && a.dofs == b.dofs && a.values == b.values
}

private func testW2GeneralizedContactMatchesLegacy() throws {
    var summary: [String] = []
    for item in try nearContactCases() {
        let legacy = LegacyBoundaryIntegratedContact.evaluate(
            positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
            dofByParticle: item.dofByParticle, dofCount: item.dofCount
        )
        let current = BoundaryIntegratedContact.evaluate(
            positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
            dofByParticle: item.dofByParticle, dofCount: item.dofCount
        )
        try expect(legacy.rows.count > 0 && legacy.energy > 0.0, "\(item.name) must activate contact")
        let bitwise = legacy.energy == current.energy && legacy.gradient == current.gradient
            && legacy.baseGradient == current.baseGradient && legacy.rows.count == current.rows.count
            && zip(legacy.rows, current.rows).allSatisfy(rowsEqual)
        if item.multiGroup {
            // Legacy visits groups in Dictionary storage order, which Swift seeds per table; compare as multisets.
            let key: (BoundaryIntegratedSpectralRow) -> String = { "\($0.dofs)|\($0.secondDerivative)|\($0.firstDerivative)|\($0.values)" }
            try expect(legacy.rows.map(key).sorted() == current.rows.map(key).sorted(), "\(item.name) rows must match as a multiset")
            let energyError = abs(legacy.energy - current.energy) / legacy.energy
            let gradientScale = legacy.gradient.reduce(0.0) { max($0, abs($1)) }
            let gradientError = zip(legacy.gradient, current.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
            let baseError = zip(legacy.baseGradient, current.baseGradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
            try expect(energyError <= 4.0 * Double.ulpOfOne && gradientError <= 4.0 * Double.ulpOfOne && baseError <= 4.0 * Double.ulpOfOne,
                       "\(item.name) order-only differences must be rounding: energy \(energyError) gradient \(gradientError) base \(baseError)")
            var legacyOrders: Set<String> = []
            var legacyEnergies: Set<UInt64> = []
            for _ in 0..<40 {
                let again = LegacyBoundaryIntegratedContact.evaluate(
                    positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
                    dofByParticle: item.dofByParticle, dofCount: item.dofCount
                )
                legacyOrders.insert(again.rows.map(key).joined(separator: ";"))
                legacyEnergies.insert(again.energy.bitPattern)
            }
            var currentOrders: Set<String> = []
            for _ in 0..<40 {
                let again = BoundaryIntegratedContact.evaluate(
                    positions: item.positions, restPositions: item.rest, rings: item.rings, shearModulusMu2D: 73.9,
                    dofByParticle: item.dofByParticle, dofCount: item.dofCount
                )
                currentOrders.insert(again.rows.map(key).joined(separator: ";") + "#\(again.energy.bitPattern)")
            }
            try expect(currentOrders.count == 1, "\(item.name) generalized evaluation must be deterministic")
            summary.append("\(item.name): rows=\(legacy.rows.count) bitwiseThisCall=\(bitwise) multisetRows=true energyRel=\(energyError) gradRel=\(gradientError) baseRel=\(baseError) legacyRowOrdersOver40=\(legacyOrders.count) legacyEnergyBitPatterns=\(legacyEnergies.count) currentDistinct=\(currentOrders.count)")
        } else {
            try expect(bitwise, "\(item.name) single-group contact must be bitwise identical")
            summary.append("\(item.name): rows=\(legacy.rows.count) energy=\(legacy.energy) bitwise=true")
        }
    }
    print("W2 " + summary.joined(separator: " | "))
}

// MARK: W3-W6 two-body energy

private func twoRoundWorld(_ asset: ProbeAsset, muScaleB: Double = 1.0, swap: Bool = false, seed: UInt64 = 7) throws -> (World, IslandLayout, [Vec2]) {
    let patch = flattenedRoundPatch(asset, seed: seed)
    let a = try assetKernel(asset, positions: patch.a)
    let b = try assetKernel(asset, positions: patch.b, muScale: muScaleB)
    // Positions are deliberately not a legal material state (flattened boundary only); bypass World legality by using a
    // world built from the unflattened states and then evaluating the contact functions on the flattened positions.
    let legalA = try assetKernel(asset)
    let legalB = try assetKernel(asset, positions: asset.materialNormal.map { $0 + Vec2(x: 1.0, y: 0.0) }, muScale: muScaleB)
    let world = try World(bodies: swap ? [legalB, legalA] : [legalA, legalB], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let layout = world.makeLayout(bodyIndices: [0, 1])
    let positions = world.islandPositions(layout: layout, bodyPositions: swap ? [b.state.positions, a.state.positions] : [a.state.positions, b.state.positions])
    return (world, layout, positions)
}

private func testW3ExchangeInvariance() throws {
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset)
    let (swappedWorld, swappedLayout, swappedPositions) = try twoRoundWorld(asset, swap: true)
    let direct = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let swapped = swappedWorld.crossContact(layout: swappedLayout, positions: swappedPositions, first: 0, second: 1)
    try expect(direct.rows.count >= 20, "patch must activate many cross rows, got \(direct.rows.count)")
    let bodyDOFs = 2 * layout.bodyDOFMaps[0].filter { $0 >= 0 }.count
    func permuted(_ dof: Int) -> Int { dof < bodyDOFs ? dof + bodyDOFs : dof - bodyDOFs }
    try expect(direct.energy == swapped.energy, "E(A,B) must equal E(B,A) bitwise: \(direct.energy) vs \(swapped.energy)")
    var gradientMismatch = 0
    var baseDifference = 0.0
    let scale = direct.gradient.reduce(0.0) { max($0, abs($1)) }
    for dof in 0..<layout.dofCount {
        if direct.gradient[dof] != swapped.gradient[permuted(dof)] { gradientMismatch += 1 }
        baseDifference = max(baseDifference, abs(direct.baseGradient[dof] - swapped.baseGradient[permuted(dof)]))
    }
    try expect(gradientMismatch == 0, "exact gradient must permute bitwise, mismatches \(gradientMismatch)")
    try expect(baseDifference <= 1e-12 * scale, "baseGradient must permute to rounding: \(baseDifference / scale)")
    let activeDofs = Array(Set(direct.rows.flatMap(\.dofs))).sorted()
    let directMatrix = rowMatrix(direct.rows, dofs: activeDofs)
    let swappedMatrix = rowMatrix(swapped.rows, dofs: activeDofs.map(permuted))
    let psdError = maxAbsDifference(directMatrix, swappedMatrix) / maxAbs(directMatrix)
    try expect(psdError <= 1e-12, "PSD reconstruction must permute to rounding: \(psdError)")
    print("W3 rows=\(direct.rows.count)/\(swapped.rows.count) energy=\(direct.energy) energyBitwise=true gradientBitwise=true baseRel=\(baseDifference / scale) psdRel=\(psdError)")
}

private func testW4ActionReaction() throws {
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset, seed: 11)
    let contact = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    var force = Vec2.zero
    var torque = 0.0
    var forceScale = 0.0
    var torqueScale = 0.0
    for particle in 0..<layout.particleCount {
        let base = layout.dofByParticle[particle]
        if base < 0 { continue }
        let g = Vec2(x: contact.gradient[base], y: contact.gradient[base + 1])
        force += g
        torque += Vec2.cross(positions[particle], g)
        forceScale += g.length
        torqueScale += positions[particle].length * g.length
    }
    let activeSources = Set(contact.rows.flatMap(\.dofs)).count
    try expect(force.length <= 1e-13 * forceScale, "sum of E_AB gradient must vanish: \(force.length / forceScale)")
    try expect(abs(torque) <= 1e-13 * torqueScale, "sum of x cross E_AB gradient must vanish: \(abs(torque) / torqueScale)")
    print("W4 rows=\(contact.rows.count) activeDofs=\(activeSources) |sumF|/sum|F|=\(force.length / forceScale) |sumTorque|/sum|x||F|=\(abs(torque) / torqueScale) sum|F|=\(forceScale)N")
}

/// Single-source cross-body query against the notch target, all DOFs free; returns positions and contribution closure.
private func singleSourceQuery(_ source: Vec2, target: [Vec2], rings: [Ring], kappa: Double) -> (positions: [Vec2], evaluate: ([Vec2]) -> BoundaryIntegratedContribution) {
    let positions = target + [source]
    let graph = BoundaryIntegratedContact.TargetGraph(rings: rings, particleCount: positions.count)
    let dofs = positions.indices.map { 2 * $0 }
    return (positions, { p in
        BoundaryIntegratedContact.evaluate(positions: p, sources: [positions.count - 1], kappas: [kappa], target: graph, dofByParticle: dofs, dofCount: 2 * p.count)
    })
}

private func testW5FiniteDifferences() throws {
    // Full E_AB on the real round patch: gradient against central energy differences and exact force decomposition.
    let asset = try loadAsset("round")
    let (world, layout, positions) = try twoRoundWorld(asset, seed: 5)
    let contact = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let activeDofs = Array(Set(contact.rows.flatMap(\.dofs))).sorted()
    let step = 1e-10
    var gradientError = 0.0
    let gradientScale = contact.gradient.reduce(0.0) { max($0, abs($1)) }
    let particleByDOF = Dictionary(uniqueKeysWithValues: layout.dofByParticle.enumerated().compactMap { $0.element >= 0 ? ($0.element, $0.offset) : nil })
    for dof in activeDofs {
        var plus = positions
        var minus = positions
        let particle = particleByDOF[dof - dof % 2]!
        if dof % 2 == 0 { plus[particle].x += step; minus[particle].x -= step } else { plus[particle].y += step; minus[particle].y -= step }
        let fd = (world.crossContact(layout: layout, positions: plus, first: 0, second: 1).energy - world.crossContact(layout: layout, positions: minus, first: 0, second: 1).energy) / (2.0 * step)
        gradientError = max(gradientError, abs(fd - contact.gradient[dof]))
    }
    try expect(gradientError <= 1e-5 * gradientScale, "E_AB gradient must match energy FD: \(gradientError / gradientScale)")
    let reconstructed = reconstructGradient(contact)
    let reconstructionError = zip(reconstructed, contact.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
    try expect(reconstructionError <= 1e-13, "total gradient must equal baseGradient plus row forces: \(reconstructionError)")
    let perpendicular = sqrt(contact.baseGradient.reduce(0.0) { $0 + $1 * $1 }) / sqrt(contact.gradient.reduce(0.0) { $0 + $1 * $1 })

    // Per-group exact Hessian: single cross-body sources forming PE, PE+PE-PP (notch, uncancelled) and cancelled PP groups.
    let target = Array(notchPositions().prefix(8))
    let rings = [Ring(indices: Array(0..<8), role: .outer)]
    let sources: [(String, Vec2)] = [
        ("PE", Vec2(x: 2.5 * hContact, y: 2.5 * hContact) + Vec2(x: 0.35, y: -0.35) * hContact),
        ("PE+PE-PP", Vec2(x: 0.0, y: 1.45 * hContact)),
        ("PP-cancel", Vec2(x: 0.3 * hContact, y: -0.6 * hContact)),
    ]
    var groupSummary: [String] = []
    for (name, source) in sources {
        let query = singleSourceQuery(source, target: target, rings: rings, kappa: 2.0)
        let result = query.evaluate(query.positions)
        try expect(!result.rows.isEmpty, "\(name) query must be active")
        try expect(result.rows.allSatisfy { $0.dofs == result.rows[0].dofs }, "\(name) query must form exactly one local group")
        let dofs = Array(Set(result.rows.flatMap(\.dofs))).sorted()
        let fdStep = 1e-9
        var hessian = Array(repeating: Array(repeating: 0.0, count: dofs.count), count: dofs.count)
        var energyGradientError = 0.0
        for (column, dof) in dofs.enumerated() {
            var plus = query.positions
            var minus = query.positions
            if dof % 2 == 0 { plus[dof / 2].x += fdStep; minus[dof / 2].x -= fdStep } else { plus[dof / 2].y += fdStep; minus[dof / 2].y -= fdStep }
            let p = query.evaluate(plus)
            let m = query.evaluate(minus)
            energyGradientError = max(energyGradientError, abs((p.energy - m.energy) / (2.0 * fdStep) - result.gradient[dof]))
            for (row, other) in dofs.enumerated() { hessian[row][column] = (p.gradient[other] - m.gradient[other]) / (2.0 * fdStep) }
        }
        let symmetric = dofs.indices.map { i in dofs.indices.map { j in 0.5 * (hessian[i][j] + hessian[j][i]) } }
        var eigenResidual = 0.0
        for row in result.rows {
            let vector = dofs.map { dof in row.dofs.firstIndex(of: dof).map { row.values[$0] } ?? 0.0 }
            for i in dofs.indices {
                let product = zip(symmetric[i], vector).reduce(0.0) { $0 + $1.0 * $1.1 }
                eigenResidual = max(eigenResidual, abs(product - row.secondDerivative * vector[i]))
            }
        }
        eigenResidual /= maxAbs(symmetric)
        try expect(eigenResidual <= 1e-5, "\(name) rows must be eigenmodes of the FD Hessian: \(eigenResidual)")
        let projection = psdProjection(symmetric)
        let reconstructionMatrix = rowMatrix(result.rows, dofs: dofs)
        let psdError = maxAbsDifference(projection, reconstructionMatrix) / maxAbs(symmetric)
        let localScale = result.gradient.reduce(0.0) { max($0, abs($1)) }
        let negativeEigen = symmetricEigen(symmetric).values.filter { $0 < -1e-9 * maxAbs(symmetric) }.count
        let groupReconstruction = zip(reconstructGradient(result), result.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / localScale
        try expect(energyGradientError <= 1e-6 * localScale, "\(name) gradient FD: \(energyGradientError / localScale)")
        try expect(psdError <= 1e-5, "\(name) PSD rows must equal the projection of the exact group Hessian: \(psdError)")
        try expect(groupReconstruction <= 1e-13, "\(name) force decomposition: \(groupReconstruction)")
        groupSummary.append("\(name) rows=\(result.rows.count) negEig=\(negativeEigen) gradFDRel=\(energyGradientError / localScale) eigenRel=\(eigenResidual) psdRel=\(psdError)")
    }
    print("W5 patch rows=\(contact.rows.count) gradFDRel=\(gradientError / gradientScale) reconstructRel=\(reconstructionError) |g_perp|/|g|=\(perpendicular); " + groupSummary.joined(separator: "; "))
}

private func testW6ScaleOracleAndPairModulus() throws {
    let asset = try loadAsset("round")
    let patch = flattenedRoundPatch(asset, seed: 13)
    var a = patch.a
    let outer = asset.rings[0].indices
    // Self contact inside A as well, so the combined-ring oracle must separate it.
    let e = 40
    let normal = outwardNormal(a, ring: outer, edge: e, orientation: Geometry.signedArea(positions: asset.materialNormal, indices: outer) >= 0 ? 1.0 : -1.0)
    a[outer[5]] = (a[outer[e]] + a[outer[e + 1]]) * 0.5 + normal * (0.4 * hContact)
    let (world, layout, _) = try twoRoundWorld(asset, seed: 13)
    let positions = world.islandPositions(layout: layout, bodyPositions: [a, patch.b])
    let mu = world.bodies[0].shearModulusMu2D
    let cross = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    let count = a.count
    let ringsA = asset.rings.map { Ring(indices: $0.indices, role: $0.kind == "hole" ? .hole : .outer) }
    let ringsB = ringsA.map { Ring(indices: $0.indices.map { $0 + count }, role: $0.role) }
    let combinedPositions = a + patch.b
    let combinedRest = asset.materialNormal + asset.materialNormal
    let allFree = combinedPositions.indices.map { 2 * $0 }
    let combined = LegacyBoundaryIntegratedContact.evaluate(positions: combinedPositions, restPositions: combinedRest, rings: ringsA + ringsB, shearModulusMu2D: mu, dofByParticle: allFree, dofCount: 2 * combinedPositions.count)
    let aloneA = LegacyBoundaryIntegratedContact.evaluate(positions: a, restPositions: asset.materialNormal, rings: ringsA, shearModulusMu2D: mu, dofByParticle: a.indices.map { 2 * $0 }, dofCount: 2 * count)
    let aloneB = LegacyBoundaryIntegratedContact.evaluate(positions: patch.b, restPositions: asset.materialNormal, rings: ringsA, shearModulusMu2D: mu, dofByParticle: patch.b.indices.map { 2 * $0 }, dofCount: 2 * count)
    try expect(aloneA.energy > 0.0, "A must carry its own self contact in the oracle fixture")
    let oracle = combined.energy - aloneA.energy - aloneB.energy
    let energyError = abs(cross.energy - oracle) / cross.energy
    var gradientError = 0.0
    let scale = cross.gradient.reduce(0.0) { max($0, abs($1)) }
    for dof in 0..<(2 * combinedPositions.count) {
        let own = dof < 2 * count ? aloneA.gradient[dof] : aloneB.gradient[dof - 2 * count]
        gradientError = max(gradientError, abs(combined.gradient[dof] - own - cross.gradient[dof]))
    }
    try expect(energyError <= 1e-12, "equal-material E_AB must equal combined-ring self contact minus each body: \(energyError)")
    try expect(gradientError <= 1e-12 * scale, "equal-material E_AB gradient oracle: \(gradientError / scale)")

    let pairEqual = World.pairShearModulus(mu, mu)
    let pairSymmetric = World.pairShearModulus(2.0 * mu, 5.0 * mu) == World.pairShearModulus(5.0 * mu, 2.0 * mu)
    let rigidLimit = World.pairShearModulus(mu, 1e12 * mu) / (2.0 * mu)
    try expectNear(pairEqual, mu, tolerance: 1e-14 * mu, "equal materials must give mu_AB = mu")
    try expect(pairSymmetric, "mu_AB must be symmetric")
    try expectNear(rigidLimit, 1.0, tolerance: 1e-11, "mu_B to infinity must give 2 mu_A")
    let (stiffWorld, stiffLayout, _) = try twoRoundWorld(asset, muScaleB: 3.0, seed: 13)
    let stiff = stiffWorld.crossContact(layout: stiffLayout, positions: positions, first: 0, second: 1)
    let expectedRatio = (2.0 * mu * 3.0 * mu / (mu + 3.0 * mu)) / mu
    let ratio = stiff.energy / cross.energy
    try expectNear(ratio, expectedRatio, tolerance: 1e-12, "unequal-material E_AB must scale with the harmonic mu_AB")
    print("W6 E_AB=\(cross.energy) oracle=\(oracle) energyRel=\(energyError) gradRel=\(gradientError / scale) selfA=\(aloneA.energy) muAB(mu,mu)/mu=\(pairEqual / mu) muAB(mu,1e12mu)/(2mu)=\(rigidLimit) E(mu,3mu)/E(mu,mu)=\(ratio) expected=\(expectedRatio)")
}

// MARK: W7 collinear target split

private func testW7CollinearSplitCancellation() throws {
    let side = 40.0 * hContact
    let unsplit = [Vec2(x: 0, y: 0), Vec2(x: side, y: 0), Vec2(x: side, y: side), Vec2(x: 0, y: side)]
    var split = unsplit
    split.insert(Vec2(x: 0.5 * side, y: 0), at: 1)
    var bent = unsplit
    bent.insert(Vec2(x: 0.5 * side, y: 0.3 * hContact), at: 1)
    var lines: [String] = []
    for (label, tangential) in [("above-node", 0.0), ("offset", 0.3 * hContact), ("interior", 3.0 * hContact)] {
        let query = Vec2(x: 0.5 * side + tangential, y: -0.5 * hContact)
        func psi(_ target: [Vec2]) -> BoundaryIntegratedContribution {
            singleSourceQuery(query, target: target, rings: [Ring(indices: Array(target.indices), role: .outer)], kappa: 1.0).evaluate(target + [query])
        }
        let before = psi(unsplit)
        let after = psi(split)
        let control = psi(bent)
        let qBefore = 2 * unsplit.count
        let qAfter = 2 * split.count
        let energyError = abs(after.energy - before.energy) / before.energy
        let forceError = max(abs(after.gradient[qAfter] - before.gradient[qBefore]), abs(after.gradient[qAfter + 1] - before.gradient[qBefore + 1])) / Vec2(x: before.gradient[qBefore], y: before.gradient[qBefore + 1]).length
        try expect(before.energy > 0.0, "\(label) query must be active")
        try expect(energyError <= 1e-13, "\(label) collinear split must leave Psi_B unchanged: \(energyError)")
        try expect(forceError <= 1e-12, "\(label) collinear split must leave the query force unchanged: \(forceError)")
        let controlChange = abs(control.energy - before.energy) / before.energy
        try expect(controlChange > 1e-3, "\(label) non-collinear split must change the energy: \(controlChange)")
        lines.append("\(label) energyRel=\(energyError) forceRel=\(forceError) bentControlRel=\(controlChange)")
    }
    // External straight edge: I(A->W) for one source must not depend on the quadrature split of the obstacle edge.
    // Query 0.5h above the edge; with spacing 1e-4 a split node lies 0.3h tangentially from its foot (PE+PP-PP case).
    let body = try fanKernel(boundary: [Vec2(x: 0.3e-3 + 0.3 * hContact, y: 0.5 * hContact), Vec2(x: 2e-3, y: 1e-3), Vec2(x: -1.4e-3, y: 1e-3)], center: Vec2(x: 0.3e-3, y: 0.7e-3))
    let obstacle = KinematicPolyline(vertices: [Vec2(x: 5e-3, y: 0.0), Vec2(x: -5e-3, y: 0.0), Vec2(x: -5e-3, y: -5e-3), Vec2(x: 5e-3, y: -5e-3)])
    var energies: [Double] = []
    for spacing in [1.0, 5e-3, 1e-3, 1e-4, 0.37e-3] {
        let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, kinematicQuadratureSpacing: spacing, obstacles: [obstacle]))
        let layout = world.makeLayout(bodyIndices: [0])
        let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions])
        let contribution = World.sourceContact(
            positions: positions, sources: [layout.bodySources[0][0]], weights: [layout.bodySourceWeights[0][0]], mu: 1.0,
            target: layout.obstacleTargets[0], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount
        )
        energies.append(contribution?.energy ?? 0.0)
    }
    let externalError = energies.map { abs($0 - energies[0]) / energies[0] }.max()!
    try expect(energies[0] > 0.0 && externalError <= 1e-13, "I(A->W) must be invariant to the collinear quadrature split: \(externalError)")
    print("W7 " + lines.joined(separator: "; ") + "; external I(A->W) spacings=[1,5e-3,1e-3,1e-4,3.7e-4] maxRel=\(externalError)")
}

// MARK: W8 joint Schur against a dense direct solve

private func testW8JointSchurMatchesDense() throws {
    let notchVelocities = (0..<11).map { i in Vec2(x: 1e-4 * sin(Double(i) + 0.3), y: -1e-4 * cos(Double(i))) }
    let notch = try notchKernel(velocities: notchVelocities, areaCoupling: true)
    let lower = [(-3.0, -5.0), (3.0, -5.0), (3.0, -0.5), (1.3, -0.5), (0.4, -0.5), (-1.0, -0.5), (-3.0, -0.5)].map { Vec2(x: $0.0, y: $0.1) * hContact }
    let fanVelocities = (0..<8).map { i in Vec2(x: 2e-4 * cos(Double(i)), y: 3e-4 * sin(Double(i) + 1.0)) }
    let fan = try fanKernel(boundary: lower, center: Vec2(x: 0.0, y: -2.75 * hContact), mass: 2e-9, velocities: fanVelocities, airDrag: 1e-12, tau: 0.04)
    let world = try World(bodies: [notch, fan], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let layout = world.makeLayout(bodyIndices: [0, 1])
    let h = 1.0 / 240.0
    let starts = [notch.state.positions, fan.state.positions]
    let targets = [notch.globalInertialTarget(h: h, gravity: .zero), fan.globalInertialTarget(h: h, gravity: .zero)]
    let positions = world.islandPositions(layout: layout, bodyPositions: starts)
    let (system, counts) = world.assemble(layout: layout, positions: positions, substepStart: starts, inertialTarget: targets, h: h)
    try expect(counts.crossRows > 0 && counts.selfRows > 0, "fixture must have cross and self rows: \(counts)")
    let areaRows = system.lowRankRows.filter { $0.secondDerivative == 1.0 / PrototypeDefaults.areaCompliance }.count
    try expect(areaRows == 2, "both shared-cavity rows must be present, got \(areaRows)")

    // Assembly: the island gradient equals each body's own system plus E_AB.
    var expectedGradient = Array(repeating: 0.0, count: layout.dofCount)
    for k in 0..<2 {
        let part = world.bodies[k].kernel.makeGlobalEnergySystem(
            positions: starts[k], inertialTarget: targets[k], substepStart: starts[k], h: h,
            dofByParticle: layout.bodyDOFMaps[k], dofCount: layout.dofCount, areaCoupling: .sharedCavity,
            selfContact: .boundaryIntegratedBarrier, selfContactKappas: nil, shapeEnergy: .compressionResistant
        )
        for dof in 0..<layout.dofCount { expectedGradient[dof] += part.gradient[dof] }
    }
    let cross = world.crossContact(layout: layout, positions: positions, first: 0, second: 1)
    for dof in 0..<layout.dofCount { expectedGradient[dof] += cross.gradient[dof] }
    let gradientScale = system.gradient.reduce(0.0) { max($0, abs($1)) }
    let assemblyError = zip(expectedGradient, system.gradient).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / gradientScale
    try expect(assemblyError <= 1e-14, "island gradient assembly: \(assemblyError)")

    var pattern = Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling)!
    defer { if let symbolic = pattern.symbolicFactorization { SparseCleanup(symbolic) } }
    let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern)!
    let n = layout.dofCount
    var matrix = (0..<n).map { row in (0..<n).map { row == $0 ? system.baseDiagonal[row] : 0.0 } }
    for index in system.dragOffDiagonal.indices {
        matrix[2 * index][2 * index + 1] += system.dragOffDiagonal[index]
        matrix[2 * index + 1][2 * index] += system.dragOffDiagonal[index]
    }
    for row in system.rows {
        for a in row.jacobian { for b in row.jacobian { matrix[a.dof][b.dof] += row.inverseCompliance * a.value * b.value } }
    }
    for row in system.lowRankRows {
        for a in row.jacobian { for b in row.jacobian { matrix[a.dof][b.dof] += row.secondDerivative * a.value * b.value } }
    }
    let dense = denseSolve(matrix, system.gradient.map { -$0 })
    let scale = dense.reduce(0.0) { max($0, abs($1)) }
    let error = zip(dense, linear.solution).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / scale
    try expect(error <= 1e-9, "joint Schur direction must equal the dense direct solve: \(error)")
    try expect(linear.relativeResidual <= 1e-9, "joint Schur residual: \(linear.relativeResidual)")
    print("W8 dofs=\(n) lowRank=\(system.lowRankRows.count) cross=\(counts.crossRows) self=\(counts.selfRows) area=\(areaRows) K0rows=\(system.rows.count) assemblyRel=\(assemblyError) denseRel=\(error) schurResidual=\(linear.relativeResidual)")
}

// MARK: W9 ground

private func testW9GroundDerivatives() throws {
    let heights = [0.3, 0.6, 1.5, 0.2, 0.9, 3.0]
    let bottom = heights.enumerated().map { Vec2(x: Double($0.offset) * 2.0 * hContact, y: $0.element * hContact) }
    let boundary = bottom + [Vec2(x: 10.0 * hContact, y: 20.0 * hContact), Vec2(x: 0.0, y: 20.0 * hContact)]
    let body = try fanKernel(boundary: boundary, center: Vec2(x: 5.0 * hContact, y: 10.0 * hContact), mu: 3.0, fixed: [3])
    let ground = Ground(y: 0.0)
    let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: ground))
    let layout = world.makeLayout(bodyIndices: [0])
    let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions])
    let contact = world.groundContact(layout: layout, positions: positions, body: 0, ground: ground)
    let weights = world.bodies[0].boundaryWeights
    var expected = 0.0
    for (vertex, g) in heights.enumerated() where g < 1.0 {
        let d = g * hContact
        expected += 3.0 * weights[vertex] / hContact * (-(d - hContact) * (d - hContact) * log(d / hContact))
    }
    try expectNear(contact.energy, expected, tolerance: 1e-14 * expected, "ground energy must be the per-point sum without PP terms")
    let activeFree = heights.enumerated().filter { $0.element < 1.0 && $0.offset != 3 }.map(\.offset)
    try expect(contact.rows.count == activeFree.count, "one Schur row per active free point: \(contact.rows.count)")
    try expect(Set(contact.gradient.keys) == Set(activeFree.map { layout.dofByParticle[$0] + 1 }), "ground gradient must act only on active y DOFs")
    let step = 1e-11
    var gradientError = 0.0
    var hessianError = 0.0
    var gradientScale = 0.0
    for vertex in activeFree {
        let dof = layout.dofByParticle[vertex] + 1
        var plus = positions
        var minus = positions
        plus[vertex].y += step
        minus[vertex].y -= step
        let p = world.groundContact(layout: layout, positions: plus, body: 0, ground: ground)
        let m = world.groundContact(layout: layout, positions: minus, body: 0, ground: ground)
        let g = contact.gradient[dof]!
        gradientScale = max(gradientScale, abs(g))
        gradientError = max(gradientError, abs((p.energy - m.energy) / (2.0 * step) - g))
        let curvature = contact.rows.first { $0.jacobian[0].dof == dof }!.secondDerivative
        hessianError = max(hessianError, abs(((p.gradient[dof] ?? 0.0) - (m.gradient[dof] ?? 0.0)) / (2.0 * step) - curvature) / curvature)
        for other in activeFree where other != vertex {
            let otherDOF = layout.dofByParticle[other] + 1
            try expect((p.gradient[otherDOF] ?? 0.0) == (m.gradient[otherDOF] ?? 0.0), "ground Hessian must be diagonal")
        }
    }
    try expect(gradientError <= 1e-6 * gradientScale, "ground gradient FD: \(gradientError / gradientScale)")
    try expect(hessianError <= 1e-5, "ground Hessian FD: \(hessianError)")
    let (system, counts) = world.assemble(layout: layout, positions: positions, substepStart: [body.state.positions], inertialTarget: [body.state.positions], h: 1.0 / 240.0)
    let groundFree = WorldConfiguration(boundaryDrag: .decision270)
    let plain = try World(bodies: [body], configuration: groundFree)
    let (plainSystem, _) = plain.assemble(layout: plain.makeLayout(bodyIndices: [0]), positions: positions, substepStart: [body.state.positions], inertialTarget: [body.state.positions], h: 1.0 / 240.0)
    try expect(system.baseDiagonal == plainSystem.baseDiagonal && system.baseGradient == plainSystem.baseGradient, "ground must not enter K0 or baseGradient")
    try expect(system.lowRankRows.count - plainSystem.lowRankRows.count == counts.groundRows, "ground rows must be Schur rows")
    let push = positions.indices.map { $0 == 0 ? Vec2(x: 0.0, y: -0.6 * hContact) : Vec2.zero }
    let fraction = world.earliestContactFraction(layout: layout, positions: positions, displacements: push)
    try expect(fraction != nil && abs(fraction! - 0.5) <= 1e-12, "ground CCD must return the linear root g0/-dy: \(String(describing: fraction))")
    print("W9 energy=\(contact.energy) expected=\(expected) activeRows=\(contact.rows.count) gradFDRel=\(gradientError / gradientScale) hessFDRel=\(hessianError) groundInK0=false ccdFraction=\(fraction!)")
}

// MARK: W10 ground and flat external edge scale

private func testW10GroundAndFlatWallScale() throws {
    let s = 5e-3
    let length = 0.1
    let height = 0.05
    let d = 0.5 * hContact
    func rectangleBoundary(spacing: Double) -> [Vec2] {
        var points: [Vec2] = []
        let nx = Int((length / spacing).rounded())
        let ny = Int((height / spacing).rounded())
        for i in 0..<nx { points.append(Vec2(x: Double(i) * length / Double(nx), y: d)) }
        for j in 0..<ny { points.append(Vec2(x: length, y: d + Double(j) * height / Double(ny))) }
        for i in 0..<nx { points.append(Vec2(x: length - Double(i) * length / Double(nx), y: d + height)) }
        for j in 0..<ny { points.append(Vec2(x: 0.0, y: d + height - Double(j) * height / Double(ny))) }
        return points
    }
    let mu = 5.0
    var lines: [String] = []
    for (label, bodySpacing, wallOffset, wallSpacing) in [("aligned", s, 0.0, s), ("half-offset", s, 0.5 * s, s), ("wall-2x-denser", s, 0.0, 0.5 * s)] {
        let body = try fanKernel(boundary: rectangleBoundary(spacing: bodySpacing), center: Vec2(x: 0.5 * length, y: d + 0.5 * height), mu: mu)
        let groundWorld = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)))
        let groundLayout = groundWorld.makeLayout(bodyIndices: [0])
        let groundPositions = groundWorld.islandPositions(layout: groundLayout, bodyPositions: [body.state.positions])
        let groundEnergy = groundWorld.groundContact(layout: groundLayout, positions: groundPositions, body: 0, ground: Ground(y: 0.0)).energy
        let margin = 4.0 * s
        let wall = KinematicPolyline(vertices: [
            Vec2(x: length + margin + wallOffset, y: 0.0), Vec2(x: -margin + wallOffset, y: 0.0),
            Vec2(x: -margin + wallOffset, y: -0.05), Vec2(x: length + margin + wallOffset, y: -0.05),
        ])
        let wallWorld = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, kinematicQuadratureSpacing: wallSpacing, obstacles: [wall]))
        let wallLayout = wallWorld.makeLayout(bodyIndices: [0])
        let wallPositions = wallWorld.islandPositions(layout: wallLayout, bodyPositions: [body.state.positions])
        let forward = World.sourceContact(
            positions: wallPositions, sources: wallLayout.bodySources[0], weights: wallLayout.bodySourceWeights[0], mu: mu,
            target: wallLayout.obstacleTargets[0], dofByParticle: wallLayout.dofByParticle, dofCount: wallLayout.dofCount
        )?.energy ?? 0.0
        let reverse = World.sourceContact(
            positions: wallPositions, sources: wallLayout.obstacleSources[0], weights: wallWorld.quadratures[0].weights, mu: mu,
            target: wallLayout.bodyTargets[0], dofByParticle: wallLayout.dofByParticle, dofCount: wallLayout.dofCount
        )?.energy ?? 0.0
        let wallEnergy = wallWorld.externalContact(layout: wallLayout, positions: wallPositions, body: 0, obstacle: 0).energy
        try expectNear(wallEnergy, forward + reverse, tolerance: 1e-14 * wallEnergy, "E_AW must be I(A->W)+I(W->A) scaled")
        let ratio = wallEnergy / groundEnergy
        if label == "aligned" { try expectNear(ratio, 1.0, tolerance: 1e-12, "aligned equal-density flat wall must match the ground scale") }
        lines.append("\(label) E_ground=\(groundEnergy) E_AW=\(wallEnergy) ratio=\(ratio) I(A->W)/I(W->A)=\(forward / reverse)")
    }
    print("W10 " + lines.joined(separator: "; "))
}

// MARK: W11 initial legality

private func testW11InitialLegality() throws {
    let ring = try annulusKernel(center: .zero, outerRadius: 0.05, innerRadius: 0.03, count: 24)
    let inHole = try fanKernel(boundary: circle(center: Vec2(x: 0.005, y: 0.0), radius: 0.01, count: 12), center: Vec2(x: 0.005, y: 0.0))
    _ = try World(bodies: [ring, inHole], configuration: WorldConfiguration(boundaryDrag: .decision270))
    var outcomes = ["hole: legal"]
    func expectThrow(_ label: String, _ expected: WorldInputError, _ make: () throws -> World) throws {
        do {
            _ = try make()
            throw TestFailure.assertion("\(label) must be rejected")
        } catch let error as WorldInputError {
            try expect(error == expected, "\(label): expected \(expected), got \(error)")
            outcomes.append("\(label): \(error)")
        }
    }
    let inMaterial = try fanKernel(boundary: circle(center: Vec2(x: 0.04, y: 0.0), radius: 0.004, count: 10), center: Vec2(x: 0.04, y: 0.0))
    try expectThrow("material nesting", .materialContainment(inner: 1, outer: 0)) { try World(bodies: [ring, inMaterial], configuration: WorldConfiguration(boundaryDrag: .decision270)) }
    let big = try fanKernel(boundary: circle(center: .zero, radius: 0.1, count: 16), center: .zero)
    let small = try fanKernel(boundary: circle(center: Vec2(x: 0.02, y: 0.0), radius: 0.01, count: 10), center: Vec2(x: 0.02, y: 0.0))
    try expectThrow("full nesting without hole", .materialContainment(inner: 1, outer: 0)) { try World(bodies: [big, small], configuration: WorldConfiguration(boundaryDrag: .decision270)) }
    let overlap = try fanKernel(boundary: circle(center: Vec2(x: 0.15, y: 0.0), radius: 0.1, count: 16), center: Vec2(x: 0.15, y: 0.0))
    try expectThrow("boundary intersection", .boundariesIntersect(first: 0, second: 1)) { try World(bodies: [big, overlap], configuration: WorldConfiguration(boundaryDrag: .decision270)) }
    let box = KinematicPolyline(vertices: [Vec2(x: -0.2, y: -0.2), Vec2(x: 0.2, y: -0.2), Vec2(x: 0.2, y: 0.2), Vec2(x: -0.2, y: 0.2)])
    try expectThrow("inside external polygon", .bodyInsideObstacle(body: 0, obstacle: 0)) { try World(bodies: [small], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [box])) }
    let crossingBox = KinematicPolyline(vertices: [Vec2(x: 0.025, y: -0.02), Vec2(x: 0.05, y: -0.02), Vec2(x: 0.05, y: 0.02), Vec2(x: 0.025, y: 0.02)])
    try expectThrow("external polygon crossing the boundary", .obstacleIntersectsBody(obstacle: 0, body: 0)) { try World(bodies: [small], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [crossingBox])) }
    let pebble = KinematicPolyline(vertices: [Vec2(x: -0.05, y: -0.005), Vec2(x: -0.04, y: -0.005), Vec2(x: -0.045, y: 0.005)])
    try expectThrow("external polygon inside the material", .obstacleInsideBodyMaterial(obstacle: 0, body: 0)) { try World(bodies: [big], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [pebble])) }
    try expectThrow("below ground", .bodyBelowGround(body: 0)) { try World(bodies: [small], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: -0.005))) }
    print("W11 " + outcomes.joined(separator: "; "))
}

// MARK: W12 island merge after the Newton path leaves the initial broad phase

private func testW12IslandMergeOnPathOverlap() throws {
    func square(x0: Double) -> [Vec2] {
        let corners = [Vec2(x: x0, y: 0.0), Vec2(x: x0 + 0.01, y: 0.0), Vec2(x: x0 + 0.01, y: 0.01), Vec2(x: x0, y: 0.01)]
        var points: [Vec2] = []
        for side in 0..<4 {
            let next: Vec2 = corners[(side + 1) % 4]
            points.append(corners[side])
            points.append((corners[side] + next) * 0.5)
        }
        return points
    }
    var a = try fanKernel(boundary: square(x0: 0.0), center: Vec2(x: 0.005, y: 0.005), mu: 60.0, mass: 1e-4)
    let b = try fanKernel(boundary: square(x0: 0.012), center: Vec2(x: 0.017, y: 0.005), mu: 60.0, mass: 1e-4)
    // Grab on A's right mid vertex toward a target 4 mm inside B; y = x0, so the initial x0/y boxes are 2 mm apart.
    a.setGrab(GrabConstraint(vertex: 3, target: Vec2(x: 0.016, y: 0.005), compliance: 1e-3))
    var alone = try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let aloneResult = alone.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
    let aloneReach = alone.bodies[0].kernel.state.positions[3].x
    try expect(aloneResult.stopReason.isSuccess && aloneReach > 0.012, "A alone must travel past B's boundary to exercise the merge: x=\(aloneReach)")
    var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let result = world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero)
    let segment = result.segments[0]
    try expect(result.stopReason.isSuccess, "merged island must solve: \(result.stopReason)")
    try expect(segment.islandMerges == 1 && segment.islands == [[0, 1]], "path overlap must merge the islands: \(segment.islands) merges \(segment.islandMerges)")
    try expect((segment.minimumCrossGap ?? 0.0) > 0.0 && segment.crossRows > 0, "merged solve must end in positive-gap contact")
    let reach = world.bodies[0].kernel.state.positions[3].x
    let leftB = world.bodies[1].kernel.state.positions[7].x
    let inside = world.bodies[0].kernel.state.positions.prefix(8).contains {
        World.pointInMaterial($0, rings: world.bodies[1].kernel.reference.rings, positions: world.bodies[1].kernel.state.positions)
    }
    try expect(!inside && world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "A must stay outside B after the merged solve")
    print("W12 aloneReach=\(aloneReach) islands=\(segment.islands) merges=\(segment.islandMerges) stop=\(segment.stopReason) crossRows=\(segment.crossRows) minGap=\(segment.minimumCrossGap!) reach=\(reach) BleftMid=\(leftB) outer=\(segment.outer.count)")
}

// MARK: Moving external geometry: feasible seed and atomic segments

private let hSegment = 1.0 / 240.0

/// Rectangle obstacle [x0,x1]x[y0,y1] translating with constant `velocity` from t=0 until `stop`, then at rest.
private func movingRectangle(x0: Double, x1: Double, y0: Double, y1: Double, velocity: Vec2, stop: Double = 1.0) -> KinematicPolyline {
    KinematicPolyline(
        vertices: [Vec2(x: x0, y: y0), Vec2(x: x1, y: y0), Vec2(x: x1, y: y1), Vec2(x: x0, y: y1)],
        keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: stop, offset: velocity * stop)]
    )
}

/// Boundary-only strip between two parallel rails of `count` points each, quad-strip triangulated: every particle is a
/// boundary point, so a feasible seed can translate it rigidly.
private func stripKernel(rail0: [Vec2], rail1: [Vec2], mu: Double = 60.0, mass: Double = 1e-4, tau: Double = 0.0) throws -> Kernel {
    let n = rail0.count
    let positions = rail0 + rail1
    var ring = [0] + Array(n..<(2 * n)) + Array((1..<n).reversed())
    if Geometry.signedArea(positions: positions, indices: ring) < 0.0 { ring.reverse() }
    var triangles: [TriangleShapeConstraint] = []
    for j in 0..<(n - 1) {
        for var tri in [[j, n + j, n + j + 1], [j, n + j + 1, j + 1]] {
            if Geometry.signedArea(positions: positions, indices: tri) < 0.0 { tri.swapAt(1, 2) }
            triangles.append(try TriangleShapeConstraint(i0: tri[0], i1: tri[1], i2: tri[2], referencePositions: positions, shearModulusMu2D: mu))
        }
    }
    let area = abs(Geometry.signedArea(positions: positions, indices: ring))
    let reference = ReferenceShape(
        restPositions: positions, rings: [Ring(indices: ring, role: .outer)], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: triangles
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, materialRelaxationTime: tau)
    )
}

private func norm(_ values: [Double]) -> Double { sqrt(values.reduce(0.0) { $0 + $1 * $1 }) }

private func maxDistance(_ a: [Vec2], _ b: [Vec2]) -> Double { zip(a, b).reduce(0.0) { max($0, ($1.0 - $1.1).length) } }

private func stateSnapshot(_ world: World) -> [String] {
    var lines: [String] = []
    for body in world.bodies {
        let s = body.kernel.state
        lines.append("\(s.positions.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(s.velocities.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(s.previousPositions.map { [$0.x.bitPattern, $0.y.bitPattern] })")
        lines.append("\(body.kernel.fill.bitPattern)")
    }
    lines.append("\(world.time.bitPattern) \(world.obstacleTime.bitPattern)")
    lines.append("\(world.obstacleOffsets.map { [$0.x.bitPattern, $0.y.bitPattern] })")
    return lines
}

// MARK: W13 naive baseline (task W12): wall at W1, Newton from x0

private func testW13NaiveBaselineCannotAdvance() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let gap = 0.5 * hContact
    let speed = 0.2
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: speed, y: 0.0))
    let advance = speed * hSegment
    var naive = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], newtonStart: .committedStart, maxSplitDepth: 0))
    let x0 = naive.bodies[0].kernel.state.positions
    let w1 = naive.externalFrames(at: hSegment)
    let startViolation = naive.endStateViolation([x0], external: w1)
    try expect(startViolation != nil, "x0 must be an infeasible state against the wall at W1")
    let y = [naive.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)]
    let newton = naive.solveSegment(initialIterate: [x0], inertialTarget: y, h: hSegment, external: w1)
    let newtonViolation = newton.stopReason.isSuccess ? naive.endStateViolation(newton.positions, external: w1) : newton.stopReason
    try expect(newtonViolation != nil, "Newton from x0 with the wall at W1 must not produce a committable state")
    let before = stateSnapshot(naive)
    let naiveResult = naive.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(naiveResult.stopReason == .infeasibleStart && stateSnapshot(naive) == before, "naive start must be rejected without advancing: \(naiveResult.stopReason)")
    var naiveSplit = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], newtonStart: .committedStart))
    let splitResult = naiveSplit.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(!splitResult.stopReason.isSuccess && naiveSplit.time == 0.0, "halving to depth 3 must not rescue the naive start: \(splitResult.stopReason) time \(naiveSplit.time)")
    var seeded = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], maxSplitDepth: 0))
    let seededResult = seeded.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(seededResult.stopReason.isSuccess, "seeded segment must advance: \(seededResult.stopReason)")
    let segment = seededResult.segments[0]
    let leftmost = seeded.bodies[0].kernel.state.positions[8].x - x0[8].x
    try expect((segment.minimumExternalGap ?? 0.0) > 0.0 && segment.externalRows > 0, "seeded result must end in positive-gap wall contact")
    try expect(leftmost >= advance - gap, "contact point must keep up with the wall: moved \(leftmost), wall \(advance)")
    print("W13 wallAdvance=\(advance) startGap=\(gap) naiveStart=\(startViolation!) naiveNewton=\(newton.stopReason)->\(newtonViolation!) naiveStep=\(naiveResult.stopReason) naiveSplitStep=\(splitResult.stopReason) depth=\(splitResult.failure?.splitDepth ?? -1) splits=\(splitResult.splits); seeded=\(seededResult.stopReason) seedRounds=\(segment.seedRounds) seedConstraints=\(segment.seedConstraints) externalRows=\(segment.externalRows) minGap=\(segment.minimumExternalGap!) contactPointMoved=\(leftmost)")
}

// MARK: W14 seed properties (task W13)

private func testW14SeedProperties() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: -0.05, y: 0.01), count: 17), tau: 0.04)
    let gap = 0.5 * hContact
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 0.2, y: 0.0))
    let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)
    let w0 = world.committedExternal
    let w1 = world.externalFrames(at: hSegment)
    let seed = world.feasibleSeed(x0: [x0], y: [y], from: w0, to: w1)
    guard let zs = seed.z else { throw TestFailure.assertion("seed must be found: \(seed.reason)") }
    let z = zs[0]
    let layout = world.makeLayout(bodyIndices: [0])
    let seedPath = world.relativePath(layout: layout, start: [x0], end: [z], from: w0, to: w1)
    try expect(world.earliestSpaceTimeEvent(layout: layout, positions: seedPath.positions, displacements: seedPath.displacements) == nil, "(x0,W0)->(z,W1) must be contact-free")
    let seedGap = world.contactState(positions: [z], external: w1).external ?? 0.0
    try expect(seedGap > 0.0 && !seed.constraints.isEmpty && maxDistance(z, y) > 0.0, "z must be a strictly positive-gap correction of y")
    try expect(world.bodies[0].kernel.feasiblePredictionScale(positions: x0, displacements: zip(z, x0).map { $0 - $1 }) == 1.0, "x0->z must keep every triangle feasible")
    var committed = world
    let result = committed.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason == .converged, "seeded segment must converge: \(result.stopReason)")
    let state = committed.bodies[0].kernel.state
    let x = state.positions
    try expect(maxDistance(x, z) > 1e-7, "z must not be committed")
    try expect(state.previousPositions == x0 && zip(zip(x, x0), state.velocities).allSatisfy { ($0.0 - $0.1) / hSegment == $1 }, "commit must be x with v=(x-x0)/h")
    let fromSeed = world.solveSegment(initialIterate: [z], inertialTarget: [y], h: hSegment, external: w1)
    try expect(fromSeed.positions[0] == x, "committed result must be Newton from z toward y")
    func gradientNorm(_ positions: [Vec2], target: [Vec2]) -> Double {
        let island = world.islandPositions(layout: layout, bodyPositions: [positions], external: w1)
        return norm(world.assemble(layout: layout, positions: island, substepStart: [x0], inertialTarget: [target], h: hSegment, external: w1).system.gradient)
    }
    let gradientAtX = gradientNorm(x, target: y)
    let gradientAtZ = gradientNorm(z, target: y)
    let gradientWrongTarget = gradientNorm(x, target: z)
    try expect(gradientAtX <= 1e-6 * gradientAtZ && gradientWrongTarget >= 1e3 * gradientAtX, "x must be a stationary point of the true-target energy: |g(x)|=\(gradientAtX) |g(z)|=\(gradientAtZ) |g_z(x)|=\(gradientWrongTarget)")
    let rigid = x0.map { $0 + (w1[0].translation! - w0[0].translation!) }
    let rigidPath = world.relativePath(layout: layout, start: [x0], end: [rigid], from: w0, to: w1)
    try expect(world.earliestSpaceTimeEvent(layout: layout, positions: rigidPath.positions, displacements: rigidPath.displacements) == nil, "rigid wall-following start must be feasible")
    let fromRigid = world.solveSegment(initialIterate: [rigid], inertialTarget: [y], h: hSegment, external: w1)
    try expect(fromRigid.stopReason == .converged, "Newton from the rigid start must converge: \(fromRigid.stopReason)")
    let spread = maxDistance(fromRigid.positions[0], x)
    try expect(spread <= 1e-8, "two feasible starts must reach the same solution: \(spread)")
    let externalRows = result.segments[0].externalRows
    print("W14 seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) |z-y|max=\(maxDistance(z, y)) seedGap=\(seedGap) |x-z|max=\(maxDistance(x, z)) |g_y(x)|=\(gradientAtX) |g_y(z)|=\(gradientAtZ) |g_z(x)|=\(gradientWrongTarget) outerFromSeed=\(fromSeed.outer.count) outerFromRigid=\(fromRigid.outer.count) |x_seed-x_rigid|max=\(spread) externalRows=\(externalRows) endGap=\(result.segments[0].minimumExternalGap!)")
}

// MARK: W15 sustained push (task W14)

private func testW15SustainedPush() throws {
    let radius = 0.01
    let count = 16
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: count), center: .zero, mu: 60.0, mass: 1e-3, tau: 0.04)
    let gap = 0.5 * hContact
    let speed = 0.2
    let face = -radius - gap
    let wall = movingRectangle(x0: face - 0.02, x1: face, y0: -0.05, y1: 0.05, velocity: Vec2(x: speed, y: 0.0))
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    let masses = world.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
    let totalMass = masses.reduce(0.0, +)
    func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
    let kinetic0 = kinetic()
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var externalWork = 0.0
    var drag = 0.0
    var material = 0.0
    var minimumGap = Double.infinity
    var maxRounds = 0
    var maxConstraints = 0
    var contactSubsteps = 0
    var splits = 0
    var boundaryVelocities: [Double] = []
    var centroidVelocities: [Double] = []
    var frameGaps: [Double] = []
    let substeps = 120
    for frame in 0..<(substeps / 2) {
        let result = world.step(dt: 2.0 * hSegment, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason) \(String(describing: result.failure?.reason))")
        splits += result.splits
        for segment in result.segments {
            let segmentGap = segment.minimumExternalGap ?? .infinity
            try expect(segmentGap > 0.0, "gap must stay positive")
            minimumGap = min(minimumGap, segmentGap)
            maxRounds = max(maxRounds, segment.seedRounds)
            maxConstraints = max(maxConstraints, segment.seedConstraints)
            if segment.externalRows > 0 { contactSubsteps += 1 }
            externalWork += segment.externalWork
            drag += segment.dragDissipation
            material += segment.materialDissipation
        }
        frameGaps.append(result.segments.last!.minimumExternalGap!)
        let state = world.bodies[0].kernel.state
        try expect(world.bodies[0].kernel.topologyIsValid(positions: state.positions, checkOrientation: true), "no crossing or inversion")
        let wallFace = face + world.obstacleOffsets[0].x
        let contact = (0..<count).filter { state.positions[$0].x - wallFace < hContact }
        centroidVelocities.append(zip(state.velocities, masses).reduce(0.0) { $0 + $1.0.x * $1.1 } / totalMass)
        boundaryVelocities.append(contact.isEmpty ? .nan : contact.map { state.velocities[$0].x }.reduce(0.0, +) / Double(contact.count))
    }
    let kinetic1 = kinetic()
    let stored1 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    let residual = (kinetic1 - kinetic0) + (stored1 - stored0) + drag + material - externalWork
    let contactFrames = boundaryVelocities.indices.filter { !boundaryVelocities[$0].isNaN }
    try expect(!contactFrames.isEmpty, "the wall must reach the body")
    let boundaryError = contactFrames.map { abs(boundaryVelocities[$0] - speed) / speed }.max()!
    let lastContact = contactFrames.max()!
    let finalCentroid = centroidVelocities.last!
    let impulseWork = totalMass * finalCentroid * speed
    print("W15 substeps=\(substeps) speed=\(speed) mass=\(totalMass) splits=\(splits) minGap=\(minimumGap) contactSubsteps=\(contactSubsteps) maxSeedRounds=\(maxRounds) maxSeedConstraints=\(maxConstraints) contactFrames=\(contactFrames.map { $0 + 1 }) boundaryVelRelErrInContact=\(boundaryError) finalCentroidV/v=\(finalCentroid / speed) centroidV=\(centroidVelocities.prefix(8).map { String(format: "%.4f", $0) }.joined(separator: ",")),... boundaryV=\(boundaryVelocities.prefix(8).map { $0.isNaN ? "-" : String(format: "%.4f", $0) }.joined(separator: ",")),... gapLastContact=\(frameGaps[lastContact]) gapEnd=\(frameGaps.last!) W_ext=\(externalWork) M*v_end*v=\(impulseWork) relDiff=\(abs(externalWork - impulseWork) / externalWork) dKE=\(kinetic1 - kinetic0) dStored=\(stored1 - stored0) drag=\(drag) material=\(material) residual=\(residual)")
    try expect(abs(externalWork - impulseWork) <= 1e-3 * externalWork, "external work must equal wall speed times the momentum it delivered: \(externalWork) vs \(impulseWork)")
    try expect(splits == 0, "every segment must be accepted without halving")
    try expect(boundaryError <= 0.01, "the contact-side boundary must move with the wall while in contact")
    try expect(finalCentroid >= speed && finalCentroid <= 2.0 * speed, "the body must leave at no less than the wall speed")
    try expect(zip(frameGaps[lastContact...], frameGaps[lastContact...].dropFirst()).allSatisfy { $0 < $1 }, "after the last contact the gap must grow")
}

// MARK: W16 atomic failure (task W15): two plates squeeze a thin strip

private func testW16AtomicSeedFailure() throws {
    let thickness = 1e-3
    let length = 0.01
    let rail0 = (0...4).map { Vec2(x: Double($0) * length / 4.0, y: 0.0) }
    let rail1 = rail0.map { $0 + Vec2(x: 0.0, y: thickness) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let gap = 0.5 * hContact
    let speed = 1.5
    let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: speed))
    let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: thickness + gap, y1: thickness + gap + 0.01, velocity: Vec2(x: 0.0, y: -speed))
    var world = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [lower, upper], inputHoldMode: true))
    world.setFill(0.7, body: 0)
    let before = stateSnapshot(world)
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(stateSnapshot(world) == before, "failed segment must leave positions, velocities, previous positions, fill, time and external-geometry time and offsets bitwise unchanged")
    try expect(result.stopReason == .seedInfeasible, "squeezing the strip must be reported as seed infeasible: \(result.stopReason)")
    guard let failure = result.failure else { throw TestFailure.assertion("failure record missing") }
    try expect(failure.splitDepth == 3 && failure.h == hSegment / 8.0 && result.splits == 3, "shortest failing segment must be depth 3: depth \(failure.splitDepth) h \(failure.h)")
    try expect(failure.positions[0] == strip.state.positions && failure.fills == [0.7] && failure.obstacleOffsetsEnd.count == 2
               && failure.failingEvent != nil && !failure.seedConstraints.isEmpty && failure.inertialTarget.count == 1, "frozen record must carry the start state, y, W0/W1, the constraints and the failing pair")
    let owners = Set(failure.seedConstraints.map { $0.edgeOwner } + failure.seedConstraints.map { $0.pointOwner })
    try expect(owners.contains(-1) && owners.contains(-2), "both plates must appear in the constraint set: \(owners)")
    let event = failure.failingEvent!
    // Body-only constraints have a zero right side (z = x0 satisfies them), so a contradiction needs the plate rows; the
    // constraint whose addition makes the set contradictory is the strip's own self-contact event.
    try expect(event.pointOwner == 0 && event.edgeOwner == 0, "the contradiction must appear when the strip self-contact constraint is added: point owner \(event.pointOwner), edge owner \(event.edgeOwner)")
    print("W16 reason=\(result.stopReason) splits=\(result.splits) depth=\(failure.splitDepth) h=\(failure.h) rounds=\(failure.seedRounds) constraints=\(failure.seedConstraints.count) failing=(point \(event.point) owner \(event.pointOwner), edge \(event.edge0)-\(event.edge1) owner \(event.edgeOwner), n=(\(event.normal.x),\(event.normal.y)), s=\(event.edgeParameter), t=\(event.eventFraction)) W0=\(failure.obstacleOffsetsStart.map { [$0.x, $0.y] }) W1=\(failure.obstacleOffsetsEnd.map { [$0.x, $0.y] }) stateBitwiseUnchanged=true")
}

// MARK: W17 tunneling: a fast thin plate crosses a thin strip within one segment

private func testW17RelativeCCDTunneling() throws {
    let thickness = 1e-3
    let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
    let rail1 = rail0.map { $0 + Vec2(x: thickness, y: 0.0) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let travel = 3e-3
    let plate = movingRectangle(x0: -1.5e-3, x1: -0.5e-3, y0: -0.01, y1: 0.03, velocity: Vec2(x: travel / hSegment, y: 0.0))
    var world = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate]))
    let x0 = strip.state.positions
    let w0 = world.committedExternal
    let w1 = world.externalFrames(at: hSegment)
    let layout = world.makeLayout(bodyIndices: [0])
    let path = world.relativePath(layout: layout, start: [x0], end: [x0], from: w0, to: w1)
    let relative = world.earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements)
    let fraction = BoundaryCCD.earliestContactFraction(positions: path.positions, displacements: path.displacements, edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
    let atW1 = world.islandPositions(layout: layout, bodyPositions: [x0], external: w1)
    let staticEvent = BoundaryCCD.earliestContactEvent(positions: atW1, displacements: Array(repeating: .zero, count: atW1.count), edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
    try expect(staticEvent == nil && world.endStateViolation([x0], external: w1) == nil, "fixture: with the plate at rest at W1 nothing overlaps the strip")
    try expect(relative != nil && relative!.fraction == fraction, "only the relative space-time CCD sees the crossing: \(String(describing: relative)) fraction \(String(describing: fraction))")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess, "the strip must be carried by the plate: \(result.stopReason)")
    let plateFace = -0.5e-3 + world.obstacleOffsets[0].x
    let behind = world.bodies[0].kernel.state.positions.filter { $0.x <= plateFace }.count
    let segment = result.segments[0]
    try expect(behind == 0 && (segment.minimumExternalGap ?? 0.0) > 0.0, "no strip point may be left behind the plate: \(behind)")
    print("W17 plateTravel=\(travel) relativeEvent=(t \(relative!.fraction), point \(relative!.point), edge \(relative!.edge0)-\(relative!.edge1)) staticAtW1=nil committed=\(result.stopReason) seedRounds=\(segment.seedRounds) seedConstraints=\(segment.seedConstraints) splits=\(result.splits) minStripX-plateFace=\(world.bodies[0].kernel.state.positions.map { $0.x - plateFace }.min()!) externalRows=\(segment.externalRows) W_ext=\(segment.externalWork)")
}

// MARK: W18 keyframe inside a segment: the segment is cut there, so the chord is the prescribed path

private func testW18KeyframeInsideSegment() throws {
    let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
    let rail1 = rail0.map { $0 + Vec2(x: 1e-3, y: 0.0) }
    let strip = try stripKernel(rail0: rail0, rail1: rail1)
    let reach = 3e-3
    // The 1 mm plate starts 0.5 mm left of the strip, reaches +3 mm (past the whole strip) at h/2 and is back at 0 at h,
    // so the chord W0 -> W1 of the uncut segment is zero.
    let plate = KinematicPolyline(
        vertices: [Vec2(x: -1.5e-3, y: -0.01), Vec2(x: -0.5e-3, y: -0.01), Vec2(x: -0.5e-3, y: 0.03), Vec2(x: -1.5e-3, y: 0.03)],
        keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: 0.5 * hSegment, offset: Vec2(x: reach, y: 0.0)), KinematicKeyframe(time: hSegment, offset: .zero)]
    )
    var world = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate]))
    let cuts = world.interiorKeyframeTimes(from: 0.0, to: hSegment)
    try expect(cuts == [0.5 * hSegment], "the interior keyframe must cut the segment: \(cuts)")
    // Rounding guard: 240 substeps of 1/240 s end 2.3e-15 s before a keyframe at 1 s (D1); that keyframe is no cut.
    var accumulated = 0.0
    for _ in 0..<240 { accumulated += hSegment }
    let stopping = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [movingRectangle(x0: -1.0, x1: -0.5, y0: -1.0, y1: 1.0, velocity: Vec2(x: 1.0, y: 0.0))]))
    let nearEnd = stopping.interiorKeyframeTimes(from: accumulated - hSegment, to: accumulated) + stopping.interiorKeyframeTimes(from: accumulated, to: accumulated + hSegment)
    let straddle = stopping.interiorKeyframeTimes(from: 1.0 - 0.5 * hSegment, to: 1.0 + 0.5 * hSegment)
    try expect(accumulated != 1.0 && nearEnd.isEmpty && straddle == [1.0], "a keyframe at rounding distance from a segment end must not cut, a mid-segment one must: \(accumulated) \(nearEnd) \(straddle)")
    let x0 = world.bodies[0].kernel.state.positions
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess, "the cut segment must advance: \(result.stopReason)")
    let pieces = result.segments
    try expect(pieces.count == 2 && pieces.allSatisfy { $0.h == 0.5 * hSegment && $0.splitDepth == 0 } && result.splits == 0, "two keyframe pieces of h/2: \(pieces.map(\.h))")
    try expect(world.time == hSegment && world.obstacleTime == hSegment && world.obstacleOffsets == [.zero], "the pieces must end at t0+h with W(t0+h)")
    let advance = zip(world.bodies[0].kernel.state.positions, x0).map { $0.x - $1.x }.min()!
    try expect(advance >= reach - 0.5e-3, "at h/2 the plate face is at +2.5 mm, so the whole strip must have been carried past it: \(advance)")
    try expect(pieces[0].externalWork > 0.0 && pieces[1].externalWork == 0.0, "work is booked on the pushing piece only: \(pieces.map(\.externalWork))")
    print("W18 cuts=\(cuts) snappedNearEnd=\(nearEnd) straddle=\(straddle) accumulated240-1=\(accumulated - 1.0) stop=\(result.stopReason) pieces h=\(pieces.map(\.h)) reasons=\(pieces.map(\.stopReason.rawValue)) seed=\(pieces.map(\.seedRounds))/\(pieces.map(\.seedConstraints)) minStripAdvance=\(advance) W_ext=\(pieces.map(\.externalWork)) endOffset=\(world.obstacleOffsets[0].x)")
}

// MARK: W19 hole rings take part in the world CCD

private func testW19HoleRingCCD() throws {
    let inner = 0.03
    let ring = try annulusKernel(center: .zero, outerRadius: 0.05, innerRadius: inner, count: 24, mu: 60.0)
    let radius = 0.002
    let start = inner - radius - 0.5 * hContact
    let small = try fanKernel(
        boundary: circle(center: Vec2(x: start, y: 0.0), radius: radius, count: 12), center: Vec2(x: start, y: 0.0), mu: 60.0, mass: 1e-4,
        velocities: Array(repeating: Vec2(x: 1e-3 / hSegment, y: 0.0), count: 13)
    )
    var world = try World(bodies: [ring, small], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let rings = world.bodies[0].kernel.reference.rings
    let x0 = world.bodies.map(\.kernel.state.positions)
    let y = world.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let yInMaterial = y[1].prefix(12).filter { World.pointInMaterial($0, rings: rings, positions: x0[0]) }.count
    try expect(yInMaterial > 0, "fixture: y must carry the small body across the hole edge")
    let seed = world.feasibleSeed(x0: x0, y: y, from: [], to: [])
    // Body 0 has layout offset 0, so its hole ring keeps its local indices.
    let hole = Set(rings.first { $0.role == .hole }!.indices)
    let holeConstraints = seed.constraints.filter { ($0.edgeOwner == 0 && hole.contains($0.edge0)) || ($0.pointOwner == 0 && hole.contains($0.point)) }
    try expect(seed.z != nil && !holeConstraints.isEmpty, "the seed must see the hole ring: \(seed.reason), \(holeConstraints.count) hole constraints of \(seed.constraints.count)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.splits == 0, "the segment must advance unsplit: \(result.stopReason) splits \(result.splits)")
    let state = world.bodies.map(\.kernel.state.positions)
    let inMaterial = state[1].prefix(12).filter { World.pointInMaterial($0, rings: rings, positions: state[0]) }.count
    let segment = result.segments[0]
    try expect(inMaterial == 0 && (segment.minimumCrossGap ?? 0.0) > 0.0 && segment.crossRows > 0, "the small body must stay in the hole in positive-gap contact: \(inMaterial) in material")
    print("W19 yPointsInMaterial=\(yInMaterial) seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) holeConstraints=\(holeConstraints.count) stop=\(result.stopReason) splits=\(result.splits) crossRows=\(segment.crossRows) minGap=\(segment.minimumCrossGap!) pointsInMaterial=\(inMaterial) maxX=\(state[1].map(\.x).max()!)")
}

// MARK: W20 external quadrature weights on edges that are not multiples of the spacing

private func testW20QuadratureWeights() throws {
    let spacing = 5e-3
    let vertices = [Vec2(x: 0.0, y: 0.0), Vec2(x: 0.012, y: 0.0), Vec2(x: 0.013, y: 0.007), Vec2(x: -0.001, y: 0.0065)]
    let quadrature = KinematicQuadrature(polyline: KinematicPolyline(vertices: vertices), spacing: spacing)
    var nodes: [Vec2] = []
    var following: [Double] = []
    var perimeter = 0.0
    var pieceCounts: [Int] = []
    for k in vertices.indices {
        let a = vertices[k]
        let b = vertices[(k + 1) % vertices.count]
        let length = (b - a).length
        let pieces = Int((length / spacing).rounded(.up))
        pieceCounts.append(pieces)
        perimeter += length
        for j in 0..<pieces {
            nodes.append(a + (b - a) * (Double(j) / Double(pieces)))
            following.append(length / Double(pieces))
        }
    }
    let m = nodes.count
    let expected = (0..<m).map { 0.5 * (following[$0] + following[($0 + m - 1) % m]) }
    let weightError = zip(quadrature.weights, expected).map { abs($0 - $1) / $1 }.max() ?? .infinity
    let sum = quadrature.weights.reduce(0.0, +)
    try expect(quadrature.nodes.count == m && maxDistance(quadrature.nodes, nodes) <= 1e-18 && following.allSatisfy { $0 <= spacing }, "nodes must split every edge into ceil(L/spacing) equal collinear pieces")
    try expect(weightError <= 1e-12 && abs(sum - perimeter) <= 1e-12 * perimeter && Set(expected.map { $0.bitPattern }).count > 2, "weights must be the arc-length shares: maxRel \(weightError), sum \(sum) perimeter \(perimeter)")
    print("W20 spacing=\(spacing) pieces=\(pieceCounts) nodes=\(m) weights=\(quadrature.weights.map { String(format: "%.6g", $0) }.joined(separator: ",")) maxRelToArcShare=\(weightError) sum-perimeter=\(sum - perimeter)")
}

// MARK: W21 each acceptance check rejects a constructed end state that only it can see

private func testW21AcceptanceChecks() throws {
    let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let x0 = body.state.positions
    func translated(_ d: Vec2) -> [Vec2] { x0.map { $0 + d } }
    // (a) End state wholly inside a static box: no edge crosses the box, only the point-in-polygon test sees it.
    let box = KinematicPolyline(vertices: [Vec2(x: 0.02, y: -0.02), Vec2(x: 0.06, y: -0.02), Vec2(x: 0.06, y: 0.02), Vec2(x: 0.02, y: 0.02)])
    let boxed = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [box]))
    let inside = translated(Vec2(x: 0.04, y: 0.0))
    try expect(!World.ringSetsIntersect([Ring(indices: Array(box.vertices.indices), role: .outer)], box.vertices, body.reference.rings, inside), "fixture (a): no edge may cross the box")
    let a = boxed.acceptanceViolation(x0: [x0], x: [inside], from: boxed.committedExternal, to: boxed.committedExternal)
    try expect(a?.reason == .obstacleIntersection, "an end state inside the obstacle must be rejected by the end-state check: \(String(describing: a?.reason))")
    // (b) End state past a thin static plate: the end is legal, only the space-time path CCD sees the crossing.
    let plate = KinematicPolyline(vertices: [Vec2(x: 0.008, y: -0.02), Vec2(x: 0.009, y: -0.02), Vec2(x: 0.009, y: 0.02), Vec2(x: 0.008, y: 0.02)])
    let plated = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate]))
    let past = translated(Vec2(x: 0.02, y: 0.0))
    try expect(plated.endStateViolation([past]) == nil, "fixture (b): the end state must be legal")
    let b = plated.acceptanceViolation(x0: [x0], x: [past], from: plated.committedExternal, to: plated.committedExternal)
    try expect(b?.reason == .acceptPathContact && b?.event != nil, "a path through the plate must be rejected by the path CCD: \(String(describing: b?.reason))")
    // (c) x = A x0 with A = diag(-1, -4): the end polygon is legal with the same orientation (det A = 4), but along the
    // straight path det((1-t)I + tA) = (1-2t)(1-5t) < 0 for 0.2 < t < 0.5, so every triangle inverts on the way. Self
    // contact is off so that the collapse is not reported first by the path CCD.
    let free = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, selfContact: .disabled))
    let mapped = x0.map { Vec2(x: -$0.x, y: -4.0 * $0.y) }
    try expect(free.endStateViolation([mapped]) == nil, "fixture (c): the mapped end state must be legal")
    let c = free.acceptanceViolation(x0: [x0], x: [mapped], from: [], to: [])
    try expect(c?.reason == .acceptTriangleInfeasible, "a path that inverts the triangles must be rejected by the triangle check: \(String(describing: c?.reason))")
    let control = plated.acceptanceViolation(x0: [x0], x: [translated(Vec2(x: 0.001, y: 0.0))], from: plated.committedExternal, to: plated.committedExternal)
    try expect(control == nil, "a clean short translation must pass every check: \(String(describing: control?.reason))")
    print("W21 insideBox=\(a!.reason) pastPlate=\(b!.reason) event=(point \(b!.event!.point), edge \(b!.event!.edge0)-\(b!.event!.edge1), t \(b!.event!.eventFraction)) invertedPath=\(c!.reason) control=nil")
}

// MARK: W22 seed triangle check and a successful split

private func testW22SeedTriangleAndSplit() throws {
    let radius = 0.005
    let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let gap = 0.5 * hContact
    let travel = 3e-3
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: travel / hSegment, y: 0.0), stop: hSegment)
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)
    // The wall covers 3 mm of a 5 mm radius in one segment; projecting only the constrained points drags the wall-side
    // boundary past the fixed-in-place centre, so the contact-free candidate inverts triangles.
    let seed = world.feasibleSeed(x0: [x0], y: [y], from: world.committedExternal, to: world.externalFrames(at: hSegment))
    try expect(seed.reason == .seedTriangleInfeasible && seed.z == nil && !seed.constraints.isEmpty, "the unsplit seed must be rejected by the triangle check: \(seed.reason)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.splits == 1 && result.segments.map(\.splitDepth) == [1, 1] && result.segments.map(\.h) == [0.5 * hSegment, 0.5 * hSegment], "the halves must succeed: \(result.stopReason) splits \(result.splits) h \(result.segments.map(\.h))")
    try expect(world.time == hSegment && world.obstacleTime == hSegment && world.obstacleOffsets == [wall.offset(at: hSegment)], "the halves must end at t0+h with W(t0+h): time \(world.time)")
    let state = world.bodies[0].kernel.state
    let hLocal = 0.5 * hSegment
    try expect(zip(zip(state.positions, state.previousPositions), state.velocities).allSatisfy { ($0.0 - $0.1) / hLocal == $1 }, "velocities must be (x - x0)/h with the local h of the last half")
    let leftmost = state.positions[8].x - x0[8].x
    try expect(leftmost >= travel - gap && (result.segments.last!.minimumExternalGap ?? 0.0) > 0.0, "the contact point must keep up with the wall: \(leftmost)")
    print("W22 unsplitSeed=\(seed.reason) rounds=\(seed.rounds) constraints=\(seed.constraints.count) step=\(result.stopReason) splits=\(result.splits) h=\(result.segments.map(\.h)) seed=\(result.segments.map(\.seedRounds))/\(result.segments.map(\.seedConstraints)) time=\(world.time) contactPointMoved=\(leftmost) endGap=\(result.segments.last!.minimumExternalGap!)")
}

// MARK: W23 two moving bodies: seed constraints on both sides, a successful split, a polyline-certified unsplit segment
// and post-Newton atomicity

private func twoFanWorld(relativeSpeed: Double, configuration: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270)) throws -> World {
    let radius = 0.005
    let ca = Vec2(x: -radius - 0.25 * hContact, y: 0.0)
    let cb = Vec2(x: radius + 0.25 * hContact, y: 0.001)
    let a = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5 * relativeSpeed, y: 0.0), count: 17), tau: 0.04)
    let b = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: -0.5 * relativeSpeed, y: 0.0), count: 17), tau: 0.04)
    return try World(bodies: [a, b], configuration: configuration)
}

/// Smallest n.[(z_p-x0_p) - (1-s)(z_a-x0_a) - s(z_b-x0_b)] over the constraints, recomputed from the recorded point, edge,
/// s and n with every particle's own displacement (external nodes W1-W0, fixed particles 0).
private func worstConstraintSlack(_ world: World, _ constraints: [WorldSeedConstraint], x0: [[Vec2]], z: [[Vec2]], from w0: [ExternalFrame], to w1: [ExternalFrame]) -> Double {
    let layout = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: w0)
    let start = world.islandPositions(layout: layout, bodyPositions: x0, external: w0)
    let end = world.islandPositions(layout: layout, bodyPositions: z, external: w1)
    return constraints.map { c -> Double in
        func d(_ i: Int) -> Vec2 { end[i] - start[i] }
        if c.edge0 < 0 { return Vec2.dot(c.normal, d(c.point)) }
        return Vec2.dot(c.normal, d(c.point) - d(c.edge0) * (1.0 - c.edgeParameter) - d(c.edge1) * c.edgeParameter)
    }.min() ?? .infinity
}

private func testW23TwoBodySeedAtomicitySplit() throws {
    // (i) 1 m/s: y crosses; the seed constrains points of each body against edges of the other.
    var slow = try twoFanWorld(relativeSpeed: 1.0)
    let x0 = slow.bodies.map(\.kernel.state.positions)
    let y = slow.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let seed = slow.feasibleSeed(x0: x0, y: y, from: [], to: [])
    guard let z = seed.z else { throw TestFailure.assertion("two-body seed must be found: \(seed.reason)") }
    let aOnB = seed.constraints.filter { $0.pointOwner == 0 && $0.edgeOwner == 1 }.count
    let bOnA = seed.constraints.filter { $0.pointOwner == 1 && $0.edgeOwner == 0 }.count
    let slack = worstConstraintSlack(slow, seed.constraints, x0: x0, z: z, from: [], to: [])
    let layout = slow.makeLayout(bodyIndices: [0, 1])
    let seedPath = slow.relativePath(layout: layout, start: x0, end: z, from: [], to: [])
    try expect(seed.rounds > 1 && aOnB > 0 && bOnA > 0, "the seed must constrain both bodies against each other: A on B \(aOnB), B on A \(bOnA)")
    try expect(slack >= -1e-15 && slow.earliestSpaceTimeEvent(layout: layout, positions: seedPath.positions, displacements: seedPath.displacements) == nil, "z must satisfy every two-sided constraint and its path must be contact-free: slack \(slack)")
    let slowResult = slow.step(dt: 2.0 * hSegment, substeps: 2, gravity: .zero)
    try expect(slowResult.stopReason.isSuccess && slowResult.splits == 0 && slowResult.segments[0].crossRows > 0 && (slowResult.segments[0].minimumCrossGap ?? 0.0) > 0.0, "the seeded two-body frame must advance in positive-gap contact: \(slowResult.stopReason)")
    // (ii) 4 m/s: the first segment only succeeds after halving.
    var fast = try twoFanWorld(relativeSpeed: 4.0)
    let first = fast.step(dt: hSegment, substeps: 1, gravity: .zero)
    let firstTime = fast.time
    let total = first.segments.reduce(0.0) { $0 + $1.h }
    try expect(first.stopReason.isSuccess && first.splits >= 2 && first.segments.allSatisfy { $0.h == hSegment / Double(1 << $0.splitDepth) }, "the split segment must succeed with halves of the local h: \(first.stopReason) splits \(first.splits) h \(first.segments.map(\.h))")
    try expect(abs(fast.time - hSegment) <= 4.0 * hSegment.ulp && abs(total - hSegment) <= 4.0 * hSegment.ulp, "the pieces must add up to the segment: time \(fast.time) sum \(total)")
    try expect(first.splitCauses.count == first.splits && first.splitCauses.allSatisfy { !$0.isSuccess }, "every halving must record the failure that caused it: \(first.splitCauses)")
    // Orchestrator's ruling 16 (newton-budget-impl-2026-09-25/README.md): with the default outer cap the exhausted cap
    // must not take the fast segment to the last split layer (at C = 32 the depth-2 piece used all 32 outers and only
    // depth 3 converged; at C = 64 depth 2 converges in 33).
    let exhaustedDepths = first.failedPieces.filter { $0.reason == .outerBudgetExhausted }.map(\.splitDepth)
    try expect(exhaustedDepths.allSatisfy { $0 < fast.configuration.maxSplitDepth - 1 },
               "with the default cap \(fast.configuration.outerIterationCap) no piece may exhaust the cap at split depth >= \(fast.configuration.maxSplitDepth - 1): \(exhaustedDepths)")
    let lastH = first.segments.last!.h
    try expect(fast.bodies.allSatisfy { b in zip(zip(b.kernel.state.positions, b.kernel.state.previousPositions), b.kernel.state.velocities).allSatisfy { ($0.0 - $0.1) / lastH == $1 } }, "velocities must use the local h of the last piece")
    // (iii) The next unsplit segment passes the seed and Newton; its straight chord (x0,W0)->(x,W1) reaches contact, and
    // before the polyline certificate (W37) this rejected it. The solver polyline x0 -> z -> Newton iterates -> x is
    // contact-free, so the piece is now accepted unsplit and the chord rejection only remains as the first check.
    var strict = try World(bodies: fast.bodies.map(\.kernel), configuration: WorldConfiguration(boundaryDrag: .decision270, maxSplitDepth: 0))
    let x0Strict = strict.bodies.map(\.kernel.state.positions)
    let accepted = strict.step(dt: hSegment, substeps: 1, gravity: .zero)
    let chord = strict.acceptanceViolation(x0: x0Strict, x: strict.bodies.map(\.kernel.state.positions), from: [], to: [])
    try expect(accepted.stopReason.isSuccess && accepted.splits == 0 && accepted.segments[0].polylineLegs > 0 && chord?.reason == .acceptPathContact && chord?.event != nil,
               "the unsplit segment must be certified by the polyline while its chord reaches contact: \(accepted.stopReason), legs \(accepted.segments.first?.polylineLegs ?? 0), chord \(String(describing: chord?.reason))")
    try expect((accepted.segments[0].minimumCrossGap ?? 0.0) > 0.0, "the polyline-certified end state must keep a positive gap")
    let second = fast.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(second.stopReason.isSuccess, "the split world must advance the same segment: \(second.stopReason)")
    // (iv) Post-Newton atomicity: the committed-start baseline on the W17 fixture (a plate that sweeps through a strip
    // within one piece) passes its start check at W1 and Newton (under gravity, so x - x0 differs from v0 h), and both the
    // chord and the polyline, whose first leg (x0, W0) -> (x0, W1) is swept by the plate, reach contact.
    let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
    let strip = try stripKernel(rail0: rail0, rail1: rail0.map { $0 + Vec2(x: 1e-3, y: 0.0) })
    let plate = movingRectangle(x0: -1.5e-3, x1: -0.5e-3, y0: -0.01, y1: 0.03, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0))
    var naive = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate], newtonStart: .committedStart, maxSplitDepth: 0))
    let before = stateSnapshot(naive)
    let rejected = naive.step(dt: hSegment, substeps: 1, gravity: Vec2(x: 0.0, y: -9.81))
    try expect(rejected.stopReason == .acceptPathContact && rejected.failure?.failingEvent != nil, "the swept committed-start segment must be rejected after Newton: \(rejected.stopReason)")
    try expect(stateSnapshot(naive) == before, "a failure after Newton must leave the world bitwise unchanged")
    print("W23 slow: seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) AonB=\(aOnB) BonA=\(bOnA) slack=\(slack) frame=\(slowResult.stopReason) crossRows=\(slowResult.segments[0].crossRows) gap=\(slowResult.segments[0].minimumCrossGap!); fast: first splits=\(first.splits) depths=\(first.segments.map(\.splitDepth)) causes=\(first.splitCauses.map(\.rawValue)) reasons=\(first.segments.map(\.stopReason.rawValue)) exhaustedDepths=\(exhaustedDepths) time-h=\(firstTime - hSegment); strict=\(accepted.stopReason) polylineLegs=\(accepted.segments[0].polylineLegs) chord=\(chord!.reason) event=(point \(chord!.event!.point) owner \(chord!.event!.pointOwner), edge owner \(chord!.event!.edgeOwner)) gap=\(accepted.segments[0].minimumCrossGap!); second splits=\(second.splits) depths=\(second.segments.map(\.splitDepth)) gap=\(second.segments.last!.minimumCrossGap!); postNewton=\(rejected.stopReason) unchanged=true")
}

// MARK: W24 ground seed constraint

private func testW24GroundSeed() throws {
    let radius = 0.005
    let center = Vec2(x: 0.0, y: radius + 0.5 * hContact)
    let body = try fanKernel(boundary: circle(center: center, radius: radius, count: 16), center: center, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.05, y: -0.3), count: 17), tau: 0.04)
    let gravity = Vec2(x: 0.0, y: -9.81)
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)))
    let x0 = world.bodies[0].kernel.state.positions
    let y = world.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: gravity)
    let seed = world.feasibleSeed(x0: [x0], y: [y], from: [], to: [])
    guard let z = seed.z?[0] else { throw TestFailure.assertion("ground seed must be found: \(seed.reason)") }
    let ground = seed.constraints.filter { $0.edge0 == -1 && $0.normal == Vec2(x: 0.0, y: 1.0) }
    try expect(y.contains { $0.y <= 0.0 } && !ground.isEmpty && ground.count == seed.constraints.count, "y must cross the ground and the seed must add ground constraints: \(ground.count) of \(seed.constraints.count)")
    let groundSlack = ground.map { z[$0.point].y - x0[$0.point].y }.min()!
    try expect(groundSlack >= -1e-15 && z.allSatisfy { $0.y > 0.0 }, "z must satisfy z_p.y >= x0_p.y and stay above the ground: slack \(groundSlack), min z.y \(z.map(\.y).min()!)")
    var minimumGap = Double.infinity
    var constrainedSegments = 0
    for frame in 0..<30 {
        let result = world.step(dt: 2.0 * hSegment, substeps: 2, gravity: gravity)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason)")
        for segment in result.segments {
            minimumGap = min(minimumGap, segment.minimumGroundGap ?? .infinity)
            if segment.seedConstraints > 0 { constrainedSegments += 1 }
        }
    }
    try expect(minimumGap > 0.0, "the ground gap must stay positive: \(minimumGap)")
    print("W24 seedRounds=\(seed.rounds) groundConstraints=\(ground.count) slack=\(groundSlack) frames=30 constrainedSegments=\(constrainedSegments) minGroundGap=\(minimumGap) endMinY=\(world.bodies[0].kernel.state.positions.map(\.y).min()!)")
}

// MARK: W25 seed projection in the mass metric, and fixed particles in an event pair

/// Brute-force oracle for min Sum_d metric_d (z_d - target_d)^2/2 subject to a_i . z >= rhs_i: tries every active set,
/// solves its KKT equalities densely and returns the one with nonnegative multipliers that satisfies every row.
private func kktProjection(a: [[Double]], rhs: [Double], target: [Double], metric: [Double]) -> (z: [Double], active: [Int])? {
    let n = metric.count
    for subset in 0..<(1 << a.count) {
        let active = a.indices.filter { subset & (1 << $0) != 0 }
        var z = target
        if !active.isEmpty {
            let gram = active.map { i in active.map { j in (0..<n).reduce(0.0) { $0 + a[i][$1] * a[j][$1] / metric[$1] } } }
            let residual = active.map { i in rhs[i] - (0..<n).reduce(0.0) { $0 + a[i][$1] * target[$1] } }
            let lambda = denseSolve(gram, residual)
            if lambda.contains(where: { !($0 >= -1e-14) }) { continue }
            for (k, i) in active.enumerated() { for d in z.indices { z[d] += lambda[k] * a[i][d] / metric[d] } }
        }
        let scale = max(1.0, rhs.map(abs).max() ?? 0.0)
        if a.indices.allSatisfy({ i in (0..<n).reduce(0.0) { $0 + a[i][$1] * z[$1] } >= rhs[i] - 1e-12 * scale }) { return (z, active) }
    }
    return nil
}

private func testW25SeedProjectionMetric() throws {
    // (i) Coupled rows, unequal masses: compare with a brute-force active-set KKT oracle.
    let mass = [1.0, 3.0, 0.5, 2.0, 7.0, 1.5]
    let target = [0.1, -0.2, 0.3, 0.05, -0.1, 0.2]
    let rows: [[(dof: Int, value: Double)]] = [
        [(0, 1.0), (2, -0.6), (4, -0.4)],
        [(1, 1.0), (3, -1.0)],
        [(2, 0.7), (3, 0.7), (5, -1.0)],
        [(0, -0.5), (5, 1.0), (4, 0.3)],
    ]
    let rhs = [0.4, 0.1, 0.35, 0.2]
    func dense(_ row: [(dof: Int, value: Double)]) -> [Double] {
        var v = Array(repeating: 0.0, count: mass.count)
        for entry in row { v[entry.dof] += entry.value }
        return v
    }
    let a = rows.map(dense)
    guard case .solved(let z) = World.seedProjection(rows: rows, rhs: rhs, target: target, mass: mass),
          let expected = kktProjection(a: a, rhs: rhs, target: target, metric: mass),
          let unit = kktProjection(a: a, rhs: rhs, target: target, metric: Array(repeating: 1.0, count: mass.count)) else {
        throw TestFailure.assertion("seed projection and oracle must solve the coupled problem")
    }
    let error = zip(z, expected.z).map { abs($0 - $1) }.max()!
    let metricEffect = zip(expected.z, unit.z).map { abs($0 - $1) }.max()!
    try expect(expected.active.count >= 2 && metricEffect > 1e-3, "fixture: at least two coupled active rows and a mass-sensitive optimum: active \(expected.active) effect \(metricEffect)")
    try expect(error <= 1e-12, "seed projection must equal the KKT optimum in the mass metric: \(error)")
    // (ii) Fixed particles in event pairs: B's three wall-side vertices are fixed; their displacement is 0 on the right side.
    let radius = 0.005
    let ca = Vec2(x: -radius - 0.25 * hContact, y: 0.0)
    let cb = Vec2(x: radius + 0.25 * hContact, y: 0.001)
    let bodyA = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5, y: 0.0), count: 17))
    let bodyB = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 1e-4, fixed: [7, 8, 9])
    var world = try World(bodies: [bodyA, bodyB], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let x0 = world.bodies.map(\.kernel.state.positions)
    let y = world.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let seed = world.feasibleSeed(x0: x0, y: y, from: [], to: [])
    guard let zs = seed.z else { throw TestFailure.assertion("seed with fixed particles must be found: \(seed.reason)") }
    let offset = world.makeLayout(bodyIndices: [0, 1]).particleOffsets[1]
    let fixed = Set([7, 8, 9].map { $0 + offset })
    let withFixed = seed.constraints.filter { fixed.contains($0.point) || fixed.contains($0.edge0) || fixed.contains($0.edge1) }
    let slack = worstConstraintSlack(world, seed.constraints, x0: x0, z: zs, from: [], to: [])
    try expect(!withFixed.isEmpty && [7, 8, 9].allSatisfy { zs[1][$0] == x0[1][$0] } && slack >= -1e-15, "fixed particles must stay at x0 and their constraints hold with zero fixed displacement: \(withFixed.count) constraints, slack \(slack)")
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && [7, 8, 9].allSatisfy { world.bodies[1].kernel.state.positions[$0] == x0[1][$0] }, "the step must advance with the fixed particles in place: \(result.stopReason)")
    // (iii) Two moving bodies of unequal mass (B four times heavier per point): the seed z must be the mass-metric KKT
    // projection of y onto the recorded two-sided constraints, which differs from the unit-metric projection.
    let light = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.25, y: 0.0), count: 17), tau: 0.04)
    let heavy = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 4e-4, velocities: Array(repeating: Vec2(x: -0.25, y: 0.0), count: 17), tau: 0.04)
    let pair = try World(bodies: [light, heavy], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let px0 = pair.bodies.map(\.kernel.state.positions)
    let py = pair.bodies.map { $0.kernel.globalInertialTarget(h: hSegment, gravity: .zero) }
    let pairSeed = pair.feasibleSeed(x0: px0, y: py, from: [], to: [])
    guard let pz = pairSeed.z else { throw TestFailure.assertion("two-body seed must be found: \(pairSeed.reason)") }
    let layout = pair.makeLayout(bodyIndices: [0, 1])
    let flatX0 = pair.islandPositions(layout: layout, bodyPositions: px0)
    func flat(_ values: [[Vec2]]) -> [Double] {
        var out = Array(repeating: 0.0, count: layout.dofCount)
        for (k, body) in values.enumerated() {
            for (i, p) in body.enumerated() where layout.bodyDOFMaps[k][i] >= 0 { out[layout.bodyDOFMaps[k][i]] = p.x; out[layout.bodyDOFMaps[k][i] + 1] = p.y }
        }
        return out
    }
    var metric = Array(repeating: 0.0, count: layout.dofCount)
    for (k, body) in pair.bodies.enumerated() {
        for (i, inverse) in body.kernel.state.inverseMasses.enumerated() where layout.bodyDOFMaps[k][i] >= 0 {
            metric[layout.bodyDOFMaps[k][i]] = 1.0 / inverse
            metric[layout.bodyDOFMaps[k][i] + 1] = 1.0 / inverse
        }
    }
    var pairRows: [[Double]] = []
    var pairRHS: [Double] = []
    for c in pairSeed.constraints {
        var row = Array(repeating: 0.0, count: layout.dofCount)
        var bound = 0.0
        for (particle, coefficient) in [(c.point, 1.0), (c.edge0, -(1.0 - c.edgeParameter)), (c.edge1, -c.edgeParameter)] {
            let base = layout.dofByParticle[particle]
            row[base] += coefficient * c.normal.x
            row[base + 1] += coefficient * c.normal.y
            bound += coefficient * Vec2.dot(c.normal, flatX0[particle])
        }
        pairRows.append(row)
        pairRHS.append(bound)
    }
    let pairTarget = flat(py)
    guard let pairExpected = kktProjection(a: pairRows, rhs: pairRHS, target: pairTarget, metric: metric),
          let pairUnit = kktProjection(a: pairRows, rhs: pairRHS, target: pairTarget, metric: Array(repeating: 1.0, count: metric.count)) else {
        throw TestFailure.assertion("oracle must solve the recorded two-body constraints")
    }
    let correction = zip(flat(pz), pairTarget).map { abs($0 - $1) }.max()!
    let pairError = zip(flat(pz), pairExpected.z).map { abs($0 - $1) }.max()!
    let pairMetricEffect = zip(pairExpected.z, pairUnit.z).map { abs($0 - $1) }.max()!
    try expect(pairSeed.constraints.contains { $0.pointOwner != $0.edgeOwner } && pairMetricEffect > 0.1 * correction, "fixture: cross-body constraints with a mass-sensitive projection: effect \(pairMetricEffect) of correction \(correction)")
    try expect(pairError <= 1e-9 * correction, "the two-body seed must be the mass-metric projection: error \(pairError) of correction \(correction)")
    print("W25 kktError=\(error) active=\(expected.active) unitMetricShift=\(metricEffect); twoBodyUnequalMass: constraints=\(pairSeed.constraints.count) active=\(pairExpected.active.count) |z-y|max=\(correction) kktError=\(pairError) unitMetricShift=\(pairMetricEffect); fixed: seedRounds=\(seed.rounds) constraints=\(seed.constraints.count) withFixed=\(withFixed.count) slack=\(slack) step=\(result.stopReason) crossRows=\(result.segments.last!.crossRows)")
}

// MARK: W26 drag and material dissipation ledger against the energy balance under h-refinement

private func testW26LedgerRefinement() throws {
    let radius = 0.005
    let frames = 24
    func run(substeps: Int) throws -> (residual: Double, drag: Double, material: Double) {
        let boundary = circle(center: .zero, radius: radius, count: 16)
        let velocities = (boundary + [.zero]).map { Vec2(x: 0.01 * $0.x / radius + 0.1, y: -0.01 * $0.y / radius) }
        let body = try fanKernel(boundary: boundary, center: .zero, mu: 60.0, mass: 0.1, velocities: velocities, airDrag: 0.1, tau: 0.04)
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
        let masses = world.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
        func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
        let kinetic0 = kinetic()
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var drag = 0.0
        var material = 0.0
        for frame in 0..<frames {
            let result = world.step(dt: 2.0 * hSegment, substeps: substeps, gravity: .zero)
            try expect(result.stopReason.isSuccess, "substeps \(substeps) frame \(frame): \(result.stopReason)")
            for segment in result.segments {
                try expect(segment.dragDissipation >= 0.0 && segment.materialDissipation >= 0.0, "dissipation must be nonnegative: drag \(segment.dragDissipation) material \(segment.materialDissipation)")
                drag += segment.dragDissipation
                material += segment.materialDissipation
            }
        }
        let stored1 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        return ((kinetic() - kinetic0) + (stored1 - stored0) + drag + material, drag, material)
    }
    let coarse = try run(substeps: 8)
    let fine = try run(substeps: 16)
    // Implicit Euler dissipates O(h): the residual halves with h and its extrapolation 2 r(h/2) - r(h) vanishes, which holds
    // only if the ledger books the true drag and material dissipation.
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    let scale = fine.drag + fine.material
    try expect(fine.drag > 0.1 * scale && fine.material > 0.1 * scale, "fixture: both dissipations must matter: drag \(fine.drag) material \(fine.material)")
    try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * scale, "the ledger residual must be first-order numerical dissipation: ratio \(ratio), extrapolated \(extrapolated) of \(scale)")
    print("W26 frames=\(frames) residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) extrapolated/(drag+material)=\(extrapolated / scale) drag(16)=\(fine.drag) material(16)=\(fine.material)")
}

// MARK: Window geometry (decision 272 phase 2, task I1)

private let windowRect = WindowRectangle(left: -0.1, right: 0.15, bottom: -0.05, top: 0.08)

private func staticWindow(radius: Double, rect: WindowRectangle = windowRect) -> KinematicWindow {
    KinematicWindow(radius: radius, keyframes: [WindowKeyframe(time: 0.0, rectangle: rect)])
}

/// Signed distance to a closed polygon (positive outside, 0 on it).
private func polygonSignedDistance(_ p: Vec2, _ vertices: [Vec2]) -> Double {
    var distance = Double.infinity
    for k in vertices.indices { distance = min(distance, World.pointSegmentDistance(p, vertices[k], vertices[(k + 1) % vertices.count])) }
    return World.pointInRing(p, indices: Array(vertices.indices), positions: vertices) ? -distance : distance
}

/// Points on the true rounded-rectangle boundary: `perSide` on every straight part and `perArc` on every quarter arc,
/// plus every tangent point angle k*theta of the circumscribed polygon.
private func trueBoundarySamples(_ window: KinematicWindow, _ rect: WindowRectangle, perSide: Int, perArc: Int) -> [Vec2] {
    let r = window.radius
    let n = window.quarterSegments
    let theta = 0.5 * Double.pi / Double(n)
    var points: [Vec2] = []
    for j in 0...perSide {
        let u = Double(j) / Double(perSide)
        let x = (rect.left + r) + u * (rect.right - rect.left - 2.0 * r)
        let y = (rect.bottom + r) + u * (rect.top - rect.bottom - 2.0 * r)
        points += [Vec2(x: x, y: rect.bottom), Vec2(x: x, y: rect.top), Vec2(x: rect.left, y: y), Vec2(x: rect.right, y: y)]
    }
    let centers = [(Vec2(x: rect.right - r, y: rect.bottom + r), -0.5 * Double.pi), (Vec2(x: rect.right - r, y: rect.top - r), 0.0),
                   (Vec2(x: rect.left + r, y: rect.top - r), 0.5 * Double.pi), (Vec2(x: rect.left + r, y: rect.bottom + r), Double.pi)]
    for (center, start) in centers {
        var angles = (0...perArc).map { start + 0.5 * Double.pi * Double($0) / Double(perArc) }
        angles += (0...n).map { start + Double($0) * theta }
        points += angles.map { center + Vec2(x: cos($0), y: sin($0)) * r }
    }
    return points
}

private func testW27WindowPolygon() throws {
    let tolerance = KinematicWindow.geometryTolerance
    var report: [String] = []
    for radius in [0.0, 1e-6, 1e-4, 2e-3, 0.0214] {
        let window = staticWindow(radius: radius)
        let n = window.quarterSegments
        let deviation = { (m: Int) in radius * (1.0 / cos(0.25 * Double.pi / Double(m)) - 1.0) }
        let closedForm = radius > 0.0 ? Int((0.25 * Double.pi / acos(radius / (radius + tolerance))).rounded(.up)) : 1
        try expect(deviation(n) <= tolerance && (n == 1 || deviation(n - 1) > tolerance) && n == max(closedForm, 1), "r=\(radius): n=\(n) must be the smallest count with deviation <= h/4 (closed form \(closedForm))")
        let polygon = window.polygon(windowRect)
        try expect(polygon.count == 4 * n, "r=\(radius): 4n vertices")
        // The four straight edges join the last vertex of one arc to the first of the next and are exactly axis-aligned.
        let straight = [(polygon[4 * n - 1], polygon[0]), (polygon[n - 1], polygon[n]), (polygon[2 * n - 1], polygon[2 * n]), (polygon[3 * n - 1], polygon[3 * n])]
        try expect(straight[0].0.y == windowRect.bottom && straight[0].1.y == windowRect.bottom && straight[1].0.x == windowRect.right && straight[1].1.x == windowRect.right
                   && straight[2].0.y == windowRect.top && straight[2].1.y == windowRect.top && straight[3].0.x == windowRect.left && straight[3].1.x == windowRect.left,
                   "r=\(radius): straight edges must lie exactly on the rectangle sides")
        if radius == 0.0 {
            try expect(polygon == [Vec2(x: windowRect.right, y: windowRect.bottom), Vec2(x: windowRect.right, y: windowRect.top), Vec2(x: windowRect.left, y: windowRect.top), Vec2(x: windowRect.left, y: windowRect.bottom)], "r=0 must give the rectangle")
        }
        // Measured deviation: the polygon points farthest from the true shape are its vertices.
        let measured = polygon.map { window.signedDistance($0, windowRect) }.max()!
        let minimumVertex = polygon.map { window.signedDistance($0, windowRect) }.min()!
        try expect(measured <= tolerance && abs(measured - deviation(n)) <= 1e-15 && minimumVertex >= -1e-15, "r=\(radius): vertex deviation \(measured) must equal r(1/cos-1)=\(deviation(n)) <= h/4")
        if n >= 16 { try expect(measured >= 0.85 * tolerance, "r=\(radius): with n=\(n) the deviation must be close to h/4: \(measured / tolerance)") }
        // Containment: every dense sample of the true boundary is inside the polygon or on it (to rounding).
        let samples = trueBoundarySamples(window, windowRect, perSide: 4000, perArc: 4000)
        let signed = samples.map { polygonSignedDistance($0, polygon) }
        let excess = signed.max()!
        let farthest = signed.map { -$0 }.max()!
        try expect(excess <= 1e-16, "r=\(radius): true boundary must not leave the polygon: excess \(excess)")
        try expect(farthest <= measured + 1e-15, "r=\(radius): true boundary within the deviation of the polygon: \(farthest)")
        report.append("r=\(radius) n=\(n) closedForm=\(closedForm) deviation=\(measured) ratio=\(measured / tolerance) deviation(n-1)=\(n > 1 ? deviation(n - 1) : .nan) samples=\(samples.count) maxOutside=\(excess) maxTrueToPolygon=\(farthest)")
    }
    print("W27 " + report.joined(separator: " | "))
}

/// World with one window and the World with the same polygon as a static polyline (no broad phase), one fan body each.
private func windowAndPolylineWorlds(window: KinematicWindow, body: Kernel, configuration: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270)) throws -> (World, World) {
    var windowed = configuration
    windowed.windows = [window]
    var plain = configuration
    plain.obstacles = [KinematicPolyline(vertices: window.polygon(window.rectangle(at: 0.0)))]
    return (try World(bodies: [body], configuration: windowed), try World(bodies: [body], configuration: plain))
}

private func contributionsEqual(_ a: BoundaryIntegratedContribution, _ b: BoundaryIntegratedContribution) -> Bool {
    a.energy == b.energy && a.gradient == b.gradient && a.baseGradient == b.baseGradient && a.rows.count == b.rows.count
        && zip(a.rows, b.rows).allSatisfy { rowsEqual($0.0, $0.1) }
}

/// Fan body whose vertex 0 sits at `point`, the body extending along `outward`.
private func fanAt(point: Vec2, outward: Vec2, radius: Double, count: Int, spin: Double) throws -> Kernel {
    let u = outward / outward.length
    let center = point + u * radius
    let base = atan2(-u.y, -u.x)
    let boundary = (0..<count).map { k -> Vec2 in
        if k == 0 { return point }
        let angle = base + 2.0 * Double.pi * Double(k) / Double(count) + (k % 2 == 0 ? spin : -spin) * 0.3 / Double(count)
        return center + Vec2(x: cos(angle), y: sin(angle)) * radius
    }
    return try fanKernel(boundary: boundary, center: center, mu: 60.0, mass: 1e-4)
}

private func testW28WindowBroadPhase() throws {
    let h = hContact
    var report: [String] = []
    for radius in [0.0, 2e-3] {
        let window = staticWindow(radius: radius)
        let polygon = window.polygon(windowRect)
        var rng = LCG(state: radius == 0.0 ? 11 : 13)
        var trials = 0
        var activeSourcePairs = 0
        var activeReversePairs = 0
        var nonzeroEnergies = 0
        var constructed = 0
        var minimumSlack = Double.infinity
        for trial in 0..<900 {
            // Body vertex 0 at gap d from a polygon point (random edge point, or a vertex pushed along its bisector for
            // the constructed samples), direction tilted up to 25 degrees off the outward normal (illegal draws are skipped).
            let k = Int(rng.next() * Double(polygon.count))
            let a = polygon[k], b = polygon[(k + 1) % polygon.count]
            let tangent = (b - a) / (b - a).length
            let normal = Vec2(x: tangent.y, y: -tangent.x)
            let atVertex = trial % 3 == 0
            let foot: Vec2
            var outward: Vec2
            if atVertex {
                let prev = polygon[(k + polygon.count - 1) % polygon.count]
                let incoming = (a - prev) / (a - prev).length
                outward = Vec2(x: incoming.y, y: -incoming.x) + normal
                outward = outward / outward.length
                foot = a
                constructed += 1
            } else {
                foot = a + (b - a) * rng.next()
                let tilt = (rng.next() - 0.5) * 50.0 * Double.pi / 180.0
                outward = Vec2(x: normal.x * cos(tilt) - normal.y * sin(tilt), y: normal.x * sin(tilt) + normal.y * cos(tilt))
            }
            let gap = atVertex ? 0.9 * h : (0.02 + 1.6 * rng.next()) * h
            let point = foot + outward * gap
            guard let body = try? fanAt(point: point, outward: outward, radius: 0.002 + 0.006 * rng.next(), count: 12 + Int(rng.next() * 12.0), spin: rng.next()),
                  let (windowed, plain) = try? windowAndPolylineWorlds(window: window, body: body) else { continue }
            trials += 1
            let layout = windowed.makeLayout(bodyIndices: [0])
            let positions = windowed.islandPositions(layout: layout, bodyPositions: [body.state.positions])
            let plainLayout = plain.makeLayout(bodyIndices: [0])
            let plainPositions = plain.islandPositions(layout: plainLayout, bodyPositions: [body.state.positions])
            try expect(positions == plainPositions && layout.particleCount == plainLayout.particleCount, "fixture: window and polyline must share nodes")
            let filtered = windowed.externalContact(layout: layout, positions: positions, body: 0, obstacle: 0)
            let full = plain.externalContact(layout: plainLayout, positions: plainPositions, body: 0, obstacle: 0)
            try expect(contributionsEqual(filtered, full), "r=\(radius) trial \(trial): the SDF-filtered contact must equal the full evaluation: \(filtered.energy) vs \(full.energy) rows \(filtered.rows.count) vs \(full.rows.count)")
            if full.energy > 0.0 { nonzeroEnergies += 1 }
            // Pair check: every source within h of a window piece and every window node within h of a body edge is selected.
            let frame = windowed.committedExternal[0]
            let candidates = World.windowCandidates(positions: positions, sources: layout.bodySources[0], edges: layout.bodyTargets[0].edges, window: window, rectangle: windowRect)
            let selectedSources = Set(candidates.sources.map { layout.bodySources[0][$0] })
            let selectedEdges = Set(candidates.edges)
            let nodes = layout.obstacleSources[0]
            for q in layout.bodySources[0] {
                for j in nodes.indices where World.pointSegmentDistance(positions[q], positions[nodes[j]], positions[nodes[(j + 1) % nodes.count]]) < h {
                    activeSourcePairs += 1
                    minimumSlack = min(minimumSlack, World.windowBand - window.signedDistance(positions[q], windowRect))
                    try expect(selectedSources.contains(q), "r=\(radius) trial \(trial): source \(q) within h of piece \(j) must be selected (sd \(window.signedDistance(positions[q], windowRect)))")
                }
            }
            for (e, edge) in layout.bodyTargets[0].edges.enumerated() {
                for q in nodes where World.pointSegmentDistance(positions[q], positions[edge.a], positions[edge.b]) < h {
                    activeReversePairs += 1
                    try expect(selectedEdges.contains(e), "r=\(radius) trial \(trial): body edge \(e) within h of window node \(q) must be selected")
                }
            }
            _ = frame
        }
        try expect(trials >= 500 && activeSourcePairs > 100 && activeReversePairs > 100 && nonzeroEnergies > 300, "fixture: enough active samples: trials \(trials) pairs \(activeSourcePairs)/\(activeReversePairs) nonzero \(nonzeroEnergies)")
        // CCD: a body moving up to 6 mm toward the window (static, then translating) finds the same earliest event as the
        // unfiltered polygon; the start SDF of the moving edges may be far outside the band.
        var events = 0
        var farStarts = 0
        for trial in 0..<300 {
            let k = Int(rng.next() * Double(polygon.count))
            let a = polygon[k], b = polygon[(k + 1) % polygon.count]
            let tangent = (b - a) / (b - a).length
            let normal = Vec2(x: tangent.y, y: -tangent.x)
            let foot = a + (b - a) * rng.next()
            let startGap = (0.5 + 4.0 * rng.next()) * 1e-3
            guard let body = try? fanAt(point: foot + normal * startGap, outward: normal, radius: 0.004, count: 16, spin: rng.next()),
                  let (windowed, plain) = try? windowAndPolylineWorlds(window: window, body: body) else { continue }
            let travel = startGap * (0.6 + 0.8 * rng.next())
            let direction = Vec2(x: -normal.x + 0.4 * (rng.next() - 0.5), y: -normal.y + 0.4 * (rng.next() - 0.5))
            let end = body.state.positions.map { $0 + direction / direction.length * travel }
            let layout = windowed.makeLayout(bodyIndices: [0])
            let path = windowed.relativePath(layout: layout, start: [body.state.positions], end: [end], from: windowed.committedExternal, to: windowed.committedExternal)
            let plainPath = plain.relativePath(layout: plain.makeLayout(bodyIndices: [0]), start: [body.state.positions], end: [end], from: plain.committedExternal, to: plain.committedExternal)
            let filtered = windowed.earliestSpaceTimeEvent(layout: layout, positions: path.positions, displacements: path.displacements)
            let full = plain.earliestSpaceTimeEvent(layout: plain.makeLayout(bodyIndices: [0]), positions: plainPath.positions, displacements: plainPath.displacements)
            try expect(filtered?.fraction == full?.fraction && filtered?.point == full?.point && filtered?.edge0 == full?.edge0 && filtered?.edge1 == full?.edge1,
                       "r=\(radius) CCD trial \(trial): filtered event \(String(describing: filtered)) must equal the full event \(String(describing: full))")
            let lineSearch = windowed.earliestContactFraction(layout: layout, positions: path.positions, displacements: path.displacements)
            let plainLineSearch = plain.earliestContactFraction(layout: plain.makeLayout(bodyIndices: [0]), positions: plainPath.positions, displacements: plainPath.displacements)
            try expect(lineSearch == plainLineSearch, "r=\(radius) CCD trial \(trial): line-search fraction \(String(describing: lineSearch)) vs \(String(describing: plainLineSearch))")
            if full != nil { events += 1 }
            if layout.bodyTargets[0].edges.allSatisfy({ min(window.signedDistance(path.positions[$0.a], windowRect), window.signedDistance(path.positions[$0.b], windowRect)) - 0.5 * (path.positions[$0.b] - path.positions[$0.a]).length > World.windowBand }) { farStarts += 1 }
            // Moving window, static body: the window's own motion enters the margin.
            let moving = KinematicWindow(radius: radius, keyframes: [WindowKeyframe(time: 0.0, rectangle: windowRect), WindowKeyframe(time: 1.0, rectangle: windowRect - WindowRectangle(left: normal.x, right: normal.x, bottom: normal.y, top: normal.y) * (-travel))])
            guard let movingWorld = try? World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [moving])) else { continue }
            let movingLayout = movingWorld.makeLayout(bodyIndices: [0])
            let movingPath = movingWorld.relativePath(layout: movingLayout, start: [body.state.positions], end: [body.state.positions], from: movingWorld.committedExternal, to: movingWorld.externalFrames(at: 1.0))
            let movingEvent = movingWorld.earliestSpaceTimeEvent(layout: movingLayout, positions: movingPath.positions, displacements: movingPath.displacements)
            let movingFull = BoundaryCCD.earliestContactEvent(positions: movingPath.positions, displacements: movingPath.displacements, edges: movingLayout.bodyEdges + movingLayout.windowEdges[0].edges, owners: Array(repeating: 0, count: movingLayout.bodyEdges.count) + Array(repeating: -1, count: movingLayout.windowEdges[0].edges.count), includeSameOwner: false)
            try expect(movingEvent?.fraction == movingFull?.fraction && movingEvent?.point == movingFull?.point, "r=\(radius) moving window trial \(trial): \(String(describing: movingEvent)) vs \(String(describing: movingFull))")
        }
        try expect(events > 100 && farStarts > 100, "fixture: enough CCD events with far starts: \(events) \(farStarts)")
        report.append("r=\(radius) trials=\(trials) constructedAtVertex=\(constructed) activeSourcePairs=\(activeSourcePairs) activeReversePairs=\(activeReversePairs) nonzeroEnergies=\(nonzeroEnergies) minBandSlack/h=\(minimumSlack / h) ccdEvents=\(events) ccdFarStarts=\(farStarts)")
    }
    print("W28 band=h+h/4 " + report.joined(separator: " | "))
}

/// Diamond body (square rotated 45 degrees, half-diagonal `a`) whose upper-right edge (vertices 0 and 1) faces a window
/// corner along n = (1,1)/sqrt(2); no body vertex lies within millimetres of the corner.
private func diamondKernel(a: Double, mass: Double = 1e-4, velocity: Vec2 = .zero) throws -> Kernel {
    let boundary = [Vec2(x: a, y: 0.0), Vec2(x: 0.0, y: a), Vec2(x: -a, y: 0.0), Vec2(x: 0.0, y: -a)]
    return try fanKernel(boundary: boundary, center: .zero, mu: 60.0, mass: mass, velocities: Array(repeating: velocity, count: 5))
}

/// Window of side `side` whose bottom-left corner feature faces the diamond edge midpoint at gap `gap` along n: for r = 0
/// the apex, for r > 0 the arc edge tangent at 225 degrees (a tangent angle when 45 degrees is a multiple of theta).
private func cornerWindowRectangle(a: Double, radius: Double, gap: Double, side: Double = 0.1) -> WindowRectangle {
    let s = 1.0 / 2.0.squareRoot()
    let mid = Vec2(x: 0.5 * a, y: 0.5 * a)
    let left = mid.x + gap * s - radius * (1.0 - s)
    let bottom = mid.y + gap * s - radius * (1.0 - s)
    return WindowRectangle(left: left, right: left + side, bottom: bottom, top: bottom + side)
}

private func testW29WindowCornerBarrier() throws {
    let a = 0.01
    let n = Vec2(x: 1.0, y: 1.0) / 2.0.squareRoot()
    var report: [String] = []
    for radius in [0.0, 2e-3] {
        try expect(radius == 0.0 || KinematicWindow.quarterSegments(radius: radius) % 2 == 0, "fixture: 45 degrees must be a tangent angle")
        let body = try diamondKernel(a: a)
        var energies: [Double] = []
        var reverse: [Double] = []
        var gradients: [Double] = []
        var lines: [String] = []
        for gap in [0.8, 0.4, 0.1, 1e-2, 1e-3, 1e-4].map({ $0 * hContact }) {
            let window = staticWindow(radius: radius, rect: cornerWindowRectangle(a: a, radius: radius, gap: gap))
            let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
            let frames = world.committedExternal
            let layout = world.makeLayout(bodyIndices: [0])
            let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions])
            let polygonGap = World.minimumGap(points: frames[0].corners.map { frames[0].nodes[$0] }, rings: body.reference.rings, positions: body.state.positions)
            try expect(abs(polygonGap - gap) <= 1e-6 * hContact, "fixture: polygon gap \(polygonGap) vs \(gap)")
            let parts = world.externalParts(layout: layout, positions: positions, body: 0, obstacle: 0, frame: frames[0], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount)
            let forward = parts.first.flatMap { $0 }?.energy ?? 0.0
            let backward = parts.count > 1 ? (parts[1]?.energy ?? 0.0) : 0.0
            let total = world.externalContact(layout: layout, positions: positions, body: 0, obstacle: 0)
            try expect(forward == 0.0 && backward > 0.0 && total.energy == backward, "r=\(radius) gap=\(gap): the corner must be seen by I(W->A) only: I(A->W)=\(forward) I(W->A)=\(backward)")
            // Body gradient: along +n on the two edge vertices (the force -g pushes the edge away from the corner).
            var g = Vec2.zero
            for particle in [0, 1] {
                let base = layout.dofByParticle[particle]
                g += Vec2(x: total.gradient[base], y: total.gradient[base + 1])
            }
            let tangential = abs(Vec2.cross(n, g))
            try expect(Vec2.dot(g, n) > 0.0 && tangential <= 1e-6 * g.length, "r=\(radius) gap=\(gap): body gradient must point along +n: \(g)")
            // Finite differences: body edge moved along n, and the window moved along n (generalized force via the ledger).
            let step = 1e-3 * gap
            func energy(bodyShift: Double, windowShift: Double) throws -> Double {
                let shifted = body.state.positions.enumerated().map { $0.offset < 2 ? $0.element + n * bodyShift : $0.element }
                let moved = staticWindow(radius: radius, rect: cornerWindowRectangle(a: a, radius: radius, gap: gap + windowShift))
                let w = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [moved]))
                return w.externalEnergy(positions: [shifted], external: w.committedExternal, obstacle: 0)
            }
            let fdBody = (try energy(bodyShift: step, windowShift: 0.0) - energy(bodyShift: -step, windowShift: 0.0)) / (2.0 * step)
            try expect(abs(fdBody - Vec2.dot(g, n)) <= 1e-4 * abs(fdBody), "r=\(radius) gap=\(gap): body gradient FD \(fdBody) vs \(Vec2.dot(g, n))")
            let rate = world.externalRate(positions: [body.state.positions], frames: frames, obstacle: 0, nodeChange: Array(repeating: n, count: frames[0].nodes.count), weightChange: Array(repeating: 0.0, count: frames[0].nodes.count))
            let fdWindow = (try energy(bodyShift: 0.0, windowShift: step) - energy(bodyShift: 0.0, windowShift: -step)) / (2.0 * step)
            try expect(rate < 0.0 && abs(fdWindow - rate) <= 1e-4 * abs(fdWindow), "r=\(radius) gap=\(gap): dE/dW.n \(rate) must be negative and match FD \(fdWindow)")
            energies.append(total.energy)
            reverse.append(backward)
            gradients.append(g.length)
            lines.append("gap/h=\(gap / hContact) E=\(total.energy) |g|=\(g.length) dE/dW.n=\(rate) fdW=\(fdWindow) rows=\(total.rows.count)")
        }
        try expect(zip(energies, energies.dropFirst()).allSatisfy { $0 < $1 } && zip(gradients, gradients.dropFirst()).allSatisfy { $0 < $1 }, "r=\(radius): energy and gradient must grow as the gap closes")
        // Divergence: b ~ h^2 log(h/d) and b' ~ h^2/d as d -> 0.
        try expect(energies[5] / energies[3] > 1.9 && gradients[5] / gradients[3] > 90.0, "r=\(radius): barrier must diverge: E ratio \(energies[5] / energies[3]) |g| ratio \(gradients[5] / gradients[3])")
        report.append("r=\(radius): " + lines.joined(separator: "; ") + " E(1e-4h)/E(1e-2h)=\(energies[5] / energies[3]) |g|(1e-4h)/|g|(1e-2h)=\(gradients[5] / gradients[3])")
    }
    print("W29 " + report.joined(separator: " | "))
}

private func testW30WindowCornerPush() throws {
    let a = 0.01
    let n = Vec2(x: 1.0, y: 1.0) / 2.0.squareRoot()
    let speed = 0.3
    var report: [String] = []
    for radius in [0.0, 2e-3] {
        let body = try diamondKernel(a: a, mass: 1e-3)
        let start = cornerWindowRectangle(a: a, radius: radius, gap: 0.5 * hContact)
        let travel = -speed * 0.1
        let shift = WindowRectangle(left: n.x, right: n.x, bottom: n.y, top: n.y) * travel
        let window = KinematicWindow(radius: radius, keyframes: [WindowKeyframe(time: 0.0, rectangle: start), WindowKeyframe(time: 0.1, rectangle: start + shift)])
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
        let mid0 = (body.state.positions[0] + body.state.positions[1]) * 0.5
        var minimumGap = Double.infinity
        var maxRows = 0
        var seedConstraints = 0
        for frame in 0..<12 {
            let result = world.step(gravity: .zero)
            try expect(result.stopReason.isSuccess, "r=\(radius) frame \(frame): the corner push must advance: \(result.stopReason) \(String(describing: result.failure?.reason))")
            for segment in result.segments {
                minimumGap = min(minimumGap, segment.minimumExternalGap ?? .infinity)
                maxRows = max(maxRows, segment.externalRows)
                seedConstraints += segment.seedConstraints
            }
            try expect(world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "r=\(radius) frame \(frame): the end state must be legal")
        }
        let positions = world.bodies[0].kernel.state.positions
        let mid = (positions[0] + positions[1]) * 0.5
        let advance = Vec2.dot(mid - mid0, -n)
        // The window corner travels 30 mm along -n; the edge midpoint must stay ahead of it with a positive gap.
        try expect(minimumGap >= 0.01 * hContact && maxRows > 0 && advance >= abs(travel) - 1e-3, "r=\(radius): the edge must be pushed ahead of the corner with a positive gap: min gap \(minimumGap) rows \(maxRows) advance \(advance)")
        report.append("r=\(radius) minGap/h=\(minimumGap / hContact) maxExternalRows=\(maxRows) seedConstraints=\(seedConstraints) midpointAdvance=\(advance) windowTravel=\(abs(travel))")
    }
    print("W30 " + report.joined(separator: " | "))
}

/// Window whose right edge moves outward at `speed` with keyframes every `interval` seconds until `stop`.
private func wideningWindow(radius: Double, speed: Double, interval: Double, stop: Double, rect: WindowRectangle = windowRect) -> KinematicWindow {
    let count = Int((stop / interval).rounded())
    return KinematicWindow(radius: radius, keyframes: (0...count).map { k in
        let t = Double(k) * interval
        var r = rect
        r.right += speed * t
        return WindowKeyframe(time: t, rectangle: r)
    })
}

private func splitFrame(_ window: KinematicWindow, at time: Double, interval: Int, spacing: Double = 5e-3) -> ExternalFrame {
    window.frame(window.rectangle(at: time), splitCounts: window.splitCounts(interval: interval, spacing: spacing))
}

/// Rectangular slab (30 mm x 5 mm, corners only, fan-triangulated) below the bottom edge of `rect`: its top edge is
/// parallel to the window edge at gap `gap`, centred at fraction `u` of the edge, so several window nodes face it.
private func slabBelowBottomEdge(_ rect: WindowRectangle, u: Double, gap: Double, mass: Double = 1e-4) throws -> Kernel {
    let cx = rect.left + u * (rect.right - rect.left)
    let top = rect.bottom - gap
    let boundary = [Vec2(x: cx - 0.015, y: top - 0.005), Vec2(x: cx + 0.015, y: top - 0.005), Vec2(x: cx + 0.015, y: top), Vec2(x: cx - 0.015, y: top)]
    return try fanKernel(boundary: boundary, center: Vec2(x: cx, y: top - 0.0025), mu: 60.0, mass: mass)
}

/// The same slab resting above the top edge of `rect` at gap `gap` (bottom edge parallel to the window edge).
private func slabAboveTopEdge(_ rect: WindowRectangle, u: Double, gap: Double, mass: Double = 1e-4) throws -> Kernel {
    let cx = rect.left + u * (rect.right - rect.left)
    let bottom = rect.top + gap
    let boundary = [Vec2(x: cx - 0.015, y: bottom), Vec2(x: cx + 0.015, y: bottom), Vec2(x: cx + 0.015, y: bottom + 0.005), Vec2(x: cx - 0.015, y: bottom + 0.005)]
    return try fanKernel(boundary: boundary, center: Vec2(x: cx, y: bottom + 0.0025), mu: 60.0, mass: mass)
}

private func testW31WindowResizeGeometry() throws {
    let spacing = 5e-3
    var report: [String] = []
    for radius in [0.0, 2e-3] {
        let window = wideningWindow(radius: radius, speed: 0.3, interval: 0.5, stop: 1.0)
        // Split counts: fixed per keyframe interval at ceil(longest length in the interval / spacing).
        let counts = (0...3).map { window.splitCounts(interval: $0, spacing: spacing) }
        for interval in 1...2 {
            let t0 = window.keyframes[interval - 1].time, t1 = window.keyframes[interval].time
            let samples = (0...50).map { t0 + (t1 - t0) * Double($0) / 50.0 }
            let polygons = samples.map { window.polygon(window.rectangle(at: $0)) }
            for e in counts[interval].indices {
                let lengths = polygons.map { ($0[(e + 1) % $0.count] - $0[e]).length }
                let longest = lengths.max()!
                try expect(counts[interval][e] == max(1, Int((longest / spacing * (1.0 - 1e-12)).rounded(.up))), "r=\(radius) interval \(interval) edge \(e): count must be ceil(max length / spacing)")
            }
            // Nodes affine in time: the node at the interval midpoint is the mean of the end nodes.
            let start = splitFrame(window, at: t0, interval: interval), end = splitFrame(window, at: t1, interval: interval)
            let middle = splitFrame(window, at: 0.5 * (t0 + t1), interval: interval)
            let affine = zip(middle.nodes, zip(start.nodes, end.nodes)).map { ($0.0 - ($0.1.0 + $0.1.1) * 0.5).length }.max()!
            try expect(affine <= 1e-15, "r=\(radius) interval \(interval): nodes must move affinely: \(affine)")
            // Weights are the current arc-length shares and sum to the current perimeter; they vary continuously.
            let perimeter = zip(middle.nodes, middle.nodes.dropFirst() + [middle.nodes[0]]).reduce(0.0) { $0 + ($1.1 - $1.0).length }
            let weightSum = middle.weights.reduce(0.0, +)
            let near = splitFrame(window, at: 0.5 * (t0 + t1) + 1e-9, interval: interval)
            let jump = zip(near.weights, middle.weights).map { abs($0 - $1) }.max()!
            try expect(abs(weightSum - perimeter) <= 1e-14 && jump <= 1e-9, "r=\(radius): weights must be continuous arc-length shares: sum \(weightSum) perimeter \(perimeter) jump \(jump)")
        }
        try expect(counts[1] != counts[2] && counts[2] == counts[3], "r=\(radius): the widening edges must gain pieces at t=0.5 and keep them after the last keyframe: \(zip(counts[1], counts[2]).filter { $0 != $1 })")
        // Re-split at t = 0.5: the polygon is the same; for a body under the bottom edge I(A->W) is unchanged (collinear
        // split) and only I(W->A) jumps; the jump is the booked resample energy of the World below.
        let rect = window.rectangle(at: 0.5)
        let body = try slabBelowBottomEdge(rect, u: 0.63, gap: 0.5 * hContact)
        let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
        let old = [splitFrame(window, at: 0.5, interval: 1)]
        let new = [splitFrame(window, at: 0.5, interval: 2)]
        try expect(old[0].corners.map { old[0].nodes[$0] } == new[0].corners.map { new[0].nodes[$0] } && old[0].nodes.count < new[0].nodes.count, "the re-split must keep the polygon and add nodes")
        func parts(_ frames: [ExternalFrame]) -> (forward: Double, reverse: Double) {
            let layout = world.makeLayout(bodyIndices: [0], external: frames)
            let positions = world.islandPositions(layout: layout, bodyPositions: [body.state.positions], external: frames)
            let p = world.externalParts(layout: layout, positions: positions, body: 0, obstacle: 0, frame: frames[0], dofByParticle: layout.dofByParticle, dofCount: layout.dofCount)
            return (p.first.flatMap { $0 }?.energy ?? 0.0, p.count > 1 ? (p[1]?.energy ?? 0.0) : 0.0)
        }
        let before = parts(old), after = parts(new)
        let jump = world.externalEnergy(positions: [body.state.positions], external: new, obstacle: 0) - world.externalEnergy(positions: [body.state.positions], external: old, obstacle: 0)
        try expect(before.forward > 0.0 && abs(after.forward - before.forward) <= 1e-12 * before.forward, "r=\(radius): I(A->W) must not change under the collinear re-split: \(before.forward) -> \(after.forward)")
        try expect(after.reverse != before.reverse && abs(jump - (after.reverse - before.reverse)) <= 1e-12 * abs(before.reverse), "r=\(radius): the jump must be the I(W->A) change: \(jump) vs \(after.reverse - before.reverse)")
        report.append("r=\(radius) bottomPieces=\(counts[1][4 * window.quarterSegments - 1])->\(counts[2][4 * window.quarterSegments - 1]) nodes=\(old[0].nodes.count)->\(new[0].nodes.count) I(A->W)=\(before.forward)->\(after.forward) I(W->A)=\(before.reverse)->\(after.reverse) dE_resample=\(jump)")
    }
    print("W31 " + report.joined(separator: " | "))
}

private func testW32WindowResizeWorkLedger() throws {
    var report: [String] = []
    for radius in [0.0, 2e-3] {
        let window = wideningWindow(radius: radius, speed: 0.3, interval: 0.5, stop: 1.0)
        // Slab fixed at x under the bottom edge, 0.7 of the way along it at t = 0.2, gap 0.4h: the bottom-edge nodes slide
        // past its corners and their weights grow as the window widens.
        let body = try slabBelowBottomEdge(window.rectangle(at: 0.2), u: 0.7, gap: 0.4 * hContact)
        let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
        let x = [body.state.positions]
        func frame(_ t: Double) -> ExternalFrame { splitFrame(window, at: t, interval: 1) }
        func energy(_ t: Double) -> Double { world.externalEnergy(positions: x, external: [frame(t)], obstacle: 0) }
        // Node and weight velocities of the interval (both affine in t).
        let a = frame(0.1), b = frame(0.4)
        let nodeRate = zip(b.nodes, a.nodes).map { ($0 - $1) / 0.3 }
        let weightRate = zip(b.weights, a.weights).map { ($0 - $1) / 0.3 }
        // Pointwise: dE/dW . dW/dt equals the central difference of E(x, W(t)); the weight term is a sizeable part.
        var worst = 0.0
        var weightShare = 0.0
        for t in [0.16, 0.18, 0.2, 0.22, 0.24] {
            let rate = world.externalRate(positions: x, frames: [frame(t)], obstacle: 0, nodeChange: nodeRate, weightChange: weightRate)
            let nodeOnly = world.externalRate(positions: x, frames: [frame(t)], obstacle: 0, nodeChange: nodeRate, weightChange: Array(repeating: 0.0, count: weightRate.count))
            let fd = (energy(t + 1e-6) - energy(t - 1e-6)) / 2e-6
            worst = max(worst, abs(rate - fd) / abs(fd))
            weightShare = max(weightShare, abs(rate - nodeOnly) / abs(rate))
        }
        try expect(worst <= 1e-5 && weightShare >= 0.05, "r=\(radius): dE/dW.dW/dt must equal the FD of E(x,W(t)) (worst rel \(worst)) with a weight term that matters (\(weightShare))")
        // Pieces of 1/240 s at fixed x over [0.15, 0.2]: the path ledger of each piece equals E(x,W1) - E(x,W0), including
        // pieces in which a node slides past a slab corner (a change on the time scale h/v, far below the piece).
        let h = 1.0 / 240.0
        var worstPiece = 0.0
        var worstPieceOfChange = 0.0
        var endPointWorst = 0.0
        var total = 0.0
        var subintervals = 0
        let scale = abs(energy(0.15))
        for k in 0..<12 {
            let t0 = 0.15 + Double(k) * h, t1 = t0 + h
            let work = world.pathExternalWork(x0: x, x1: x, from: [frame(t0)], to: [frame(t1)], obstacle: 0)
            let exact = energy(t1) - energy(t0)
            worstPiece = max(worstPiece, abs(work - exact) / scale)
            worstPieceOfChange = max(worstPieceOfChange, abs(work - exact) / abs(exact))
            let endPoint = world.endPointExternalWork(x1: x, from: [frame(t0)], to: [frame(t1)], obstacle: 0)
            endPointWorst = max(endPointWorst, abs(endPoint - exact) / scale)
            total += work
            subintervals = max(subintervals, world.workSubintervals(x0: x, x1: x, from: frame(t0), to: frame(t1), external: 0))
        }
        let exactTotal = energy(0.15 + 12.0 * h) - energy(0.15)
        // Tolerances on the energy change itself (each piece changes E by about 3e-3 of E): a ledger error scaled by E
        // would pass a wrong weight interpolation.
        let totalOfChange = abs(total - exactTotal) / abs(exactTotal)
        try expect(worstPieceOfChange <= 0.07 && totalOfChange <= 0.01, "r=\(radius): each piece's path ledger must equal the energy difference: worst \(worstPieceOfChange) of the piece's change (\(worstPiece) of E), total \(total) vs \(exactTotal) (\(totalOfChange))")
        // A slab touching the fixed left edge: its nodes and weights do not move, E(x, W(t)) is constant and no work may
        // be booked, although the reaction force on the window is not zero (reaction times the right-edge motion would be).
        let leftSlab = try fanKernel(
            boundary: [Vec2(x: windowRect.left - 0.4 * hContact - 0.005, y: -0.03), Vec2(x: windowRect.left - 0.4 * hContact, y: -0.03),
                       Vec2(x: windowRect.left - 0.4 * hContact, y: 0.0), Vec2(x: windowRect.left - 0.4 * hContact - 0.005, y: 0.0)],
            center: Vec2(x: windowRect.left - 0.4 * hContact - 0.0025, y: -0.015), mu: 60.0, mass: 1e-4
        )
        let leftWorld = try World(bodies: [leftSlab], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
        let leftX = [leftSlab.state.positions]
        let leftEnergy = leftWorld.externalEnergy(positions: leftX, external: [frame(0.2)], obstacle: 0)
        let leftWork = leftWorld.pathExternalWork(x0: leftX, x1: leftX, from: [frame(0.2)], to: [frame(0.2 + h)], obstacle: 0)
        let leftEndPoint = leftWorld.endPointExternalWork(x1: leftX, from: [frame(0.2)], to: [frame(0.2 + h)], obstacle: 0)
        let reaction = leftWorld.externalRate(positions: leftX, frames: [frame(0.2)], obstacle: 0, nodeChange: Array(repeating: Vec2(x: 0.3 * h, y: 0.0), count: frame(0.2).nodes.count), weightChange: Array(repeating: 0.0, count: frame(0.2).nodes.count))
        try expect(leftEnergy > 0.0 && leftEnergy == leftWorld.externalEnergy(positions: leftX, external: [frame(0.2 + h)], obstacle: 0) && leftWork == 0.0 && leftEndPoint == 0.0 && abs(reaction) > 0.0,
                   "r=\(radius): a body on the fixed edge must receive no work: E \(leftEnergy) path \(leftWork) endPoint \(leftEndPoint) (reaction x right-edge motion \(reaction))")
        // (d) Interpolated frames inside a piece equal the frames built at that time (nodes, weights and rectangle are all
        // affine in t within a keyframe interval); the path rule and its SDF broad phase evaluate these frames.
        var interpolationError = 0.0
        for fraction in [0.25, 0.5, 0.75] {
            let direct = frame(0.2 + fraction * h)
            let interpolated = World.interpolatedFrame(frame(0.2), frame(0.2 + h), fraction)
            let rectangles = [direct.window!.rectangle, interpolated.window!.rectangle]
            interpolationError = max(interpolationError,
                                     zip(direct.nodes, interpolated.nodes).map { ($0 - $1).length }.max()!,
                                     zip(direct.weights, interpolated.weights).map { abs($0 - $1) }.max()!,
                                     abs(rectangles[0].left - rectangles[1].left), abs(rectangles[0].right - rectangles[1].right),
                                     abs(rectangles[0].bottom - rectangles[1].bottom), abs(rectangles[0].top - rectangles[1].top))
        }
        try expect(interpolationError <= 1e-15, "r=\(radius) (d): interpolated frames must equal the frames at that time: \(interpolationError)")
        // (e) A retreating edge: the right edge moves left at 0.3 m/s and its bottom-right corner passes over the top-right
        // corner of a slab 0.4h below the bottom edge within one piece. Early in the piece the slab corner is under the
        // edge; at W1 it is 1.25 mm clear of the window, so a broad phase on the end rectangle would drop it. The path rule
        // at fixed x must still equal E(x, W1) - E(x, W0).
        var shrunk = windowRect
        shrunk.right -= 0.15
        let shrinking = KinematicWindow(radius: radius, keyframes: [WindowKeyframe(time: 0.0, rectangle: windowRect), WindowKeyframe(time: 0.5, rectangle: shrunk)])
        let r0 = shrinking.rectangle(at: 0.2)
        let slabCenter = r0.right - 0.0005 - 0.015
        let retreatSlab = try slabBelowBottomEdge(r0, u: (slabCenter - r0.left) / (r0.right - r0.left), gap: 0.4 * hContact)
        let retreatWorld = try World(bodies: [retreatSlab], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [shrinking]))
        let retreatX = [retreatSlab.state.positions]
        let s0 = splitFrame(shrinking, at: 0.2, interval: 1), s1 = splitFrame(shrinking, at: 0.2 + h, interval: 1)
        let retreatExact = retreatWorld.externalEnergy(positions: retreatX, external: [s1], obstacle: 0) - retreatWorld.externalEnergy(positions: retreatX, external: [s0], obstacle: 0)
        let retreatWork = retreatWorld.pathExternalWork(x0: retreatX, x1: retreatX, from: [s0], to: [s1], obstacle: 0)
        try expect(retreatExact < 0.0 && abs(retreatWork - retreatExact) <= 1e-2 * abs(retreatExact), "r=\(radius) (e): the retreating edge's path work must equal the energy change: \(retreatWork) vs \(retreatExact)")
        report.append("r=\(radius) E(0.15)=\(scale) dE(0.15..0.2)=\(exactTotal) worstRateRelErr=\(worst) weightTermShare=\(weightShare) pathLedgerWorstPieceErr/E=\(worstPiece) pathLedgerWorstPieceErr/dEpiece=\(worstPieceOfChange) ledgerTotalErr/dE=\(totalOfChange) endPointRuleWorstPieceErr/E=\(endPointWorst) ledgerTotal=\(total) maxSubintervals=\(subintervals) leftEdgeE=\(leftEnergy) leftEdgeWork=\(leftWork) reactionTimesRightEdgeMotion=\(reaction) interpolatedFrameErr=\(interpolationError) retreatExact=\(retreatExact) retreatPathWork=\(retreatWork)")
    }
    print("W32 " + report.joined(separator: " | "))
}

private func testW33WindowResizeStep() throws {
    var report: [String] = []
    let gravity = Vec2(x: 0.0, y: -9.81)
    for radius in [0.0, 2e-3] {
        // A slab settles under gravity on the top edge of a static window for 0.5 s; then the window widens at 0.3 m/s
        // (keyframes 0.5, 0.6, 0.7 s) and the top-edge nodes slide under the slab; re-splits at 0.5 and 0.6 s.
        var keyframes = [WindowKeyframe(time: 0.0, rectangle: windowRect)]
        for t in [0.5, 0.6, 0.7] {
            var r = windowRect
            r.right += 0.3 * (t - 0.5)
            keyframes.append(WindowKeyframe(time: t, rectangle: r))
        }
        let window = KinematicWindow(radius: radius, keyframes: keyframes)
        let body = try slabAboveTopEdge(windowRect, u: 0.5, gap: 0.5 * hContact, mass: 1e-4)
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
        let masses = world.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
        func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
        for frame in 0..<60 {
            let result = world.step(gravity: gravity)
            try expect(result.stopReason.isSuccess && result.segments.allSatisfy { $0.pathExternalWork == 0.0 && $0.resampleEnergy == 0.0 }, "r=\(radius) settle frame \(frame): \(result.stopReason)")
        }
        let start = world.bodies[0].kernel.state.positions
        let kinetic0 = kinetic()
        let stored0 = world.storedEnergy(positions: [start])
        var work = 0.0, endPointWork = 0.0, resample = 0.0
        var resampleTimes: [Double] = []
        var minimumGap = Double.infinity
        var before = world.committedExternal
        var intervalsBefore = world.windowIntervals
        var x0 = [start]
        for frame in 60..<84 {
            let result = world.step(gravity: gravity)
            try expect(result.stopReason.isSuccess, "r=\(radius) frame \(frame): \(result.stopReason)")
            for (i, segment) in result.segments.enumerated() {
                work += segment.pathExternalWork
                endPointWork += segment.externalWork
                minimumGap = min(minimumGap, segment.minimumExternalGap ?? .infinity)
                if segment.windowIntervals != intervalsBefore {
                    resample += segment.resampleEnergy
                    resampleTimes.append(segment.time - segment.h)
                    // The booked jump is the potential change of the re-split at the committed start state.
                    try expect(i == 0 && segment.resampleEnergy != 0.0, "fixture: the re-split must fall on a frame start and change the reverse integral: frame \(frame) piece \(i) dE \(segment.resampleEnergy)")
                    let new = world.externalFrames(offsets: [], time: segment.time - segment.h, intervals: segment.windowIntervals)
                    let direct = world.externalEnergy(positions: x0, external: new, obstacle: 0) - world.externalEnergy(positions: x0, external: before, obstacle: 0)
                    try expect(abs(direct - segment.resampleEnergy) <= 1e-12 * abs(direct), "r=\(radius): booked resample \(segment.resampleEnergy) vs direct \(direct)")
                } else if segment.resampleEnergy != 0.0 {
                    throw TestFailure.assertion("r=\(radius): resample energy without a re-split")
                }
                intervalsBefore = segment.windowIntervals
                before = world.committedExternal
                x0 = world.bodies.map(\.kernel.state.positions)
            }
            try expect(world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "r=\(radius) frame \(frame): legal end state")
        }
        let end = world.bodies[0].kernel.state.positions
        let stored1 = world.storedEnergy(positions: [end])
        let gravityWork = zip(zip(end, start), masses).reduce(0.0) { $0 + $1.1 * Vec2.dot(gravity, $1.0.0 - $1.0.1) }
        let balance = (kinetic() - kinetic0) + (stored1 - stored0) - gravityWork - resample
        let residual = balance - work
        let endPointResidual = balance - endPointWork
        try expect(resampleTimes.count == 2 && abs(resampleTimes[0] - 0.5) < 1e-9 && abs(resampleTimes[1] - 0.6) < 1e-9 && minimumGap > 0.0, "r=\(radius): re-splits at 0.5 and 0.6 s with positive gaps: \(resampleTimes) \(minimumGap)")
        report.append("r=\(radius) resampleTimes=\(resampleTimes) resampleEnergy=\(resample) pathExternalWork=\(work) endPointExternalWork=\(endPointWork) dKE=\(kinetic() - kinetic0) dStored=\(stored1 - stored0) gravityWork=\(gravityWork) pathResidual=\(residual) endPointResidual=\(endPointResidual) minGap/h=\(minimumGap / hContact)")
    }
    print("W33 " + report.joined(separator: " | "))
}

// MARK: W34 weight and inertia are separate

private func centroidVelocity(_ state: ParticleState) -> Vec2 {
    var momentum = Vec2.zero
    var mass = 0.0
    for (v, w) in zip(state.velocities, state.inverseMasses) where w > 0.0 {
        momentum += v / w
        mass += 1.0 / w
    }
    return momentum / mass
}

private func testW34WeightAndInertia() throws {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/round-standard-mass.json"))) as! [String: Any]
    let roundRatio = (json["weight_to_inertia_ratio"] as! NSNumber).doubleValue
    let roundWeight = (json["weight_mass_kg"] as! NSNumber).doubleValue, roundInertia = (json["inertial_mass_kg"] as! NSNumber).doubleValue
    try expect(abs(roundRatio - roundWeight / roundInertia) <= 1e-15 * roundRatio, "the mass file's ratio must be weight/inertia: \(roundRatio) vs \(roundWeight / roundInertia)")
    let g = Vec2(x: 0.0, y: -9.80665)
    // (a) Two free bodies far apart, one with the round normal weight/inertia and one net buoyant: each centroid
    // accelerates with g times its own ratio (internal forces sum to zero; drag off).
    let ratios = [roundRatio, -0.4]
    let a = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-4, tau: 0.04)
    let bCenter = Vec2(x: 0.1, y: 0.0)
    let b = try fanKernel(boundary: circle(center: bCenter, radius: 0.008, count: 20), center: bCenter, mu: 60.0, mass: 3e-4, tau: 0.04)
    var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: ratios)
    let frames = 24
    for frame in 0..<frames {
        let result = world.step(gravity: g)
        try expect(result.stopReason.isSuccess && result.segments.allSatisfy { $0.crossRows == 0 }, "frame \(frame) must advance without contact: \(result.stopReason)")
    }
    let t = world.time
    var errors: [Double] = []
    var measured: [Double] = []
    for (k, ratio) in ratios.enumerated() {
        let acceleration = centroidVelocity(world.bodies[k].kernel.state) / t
        measured.append(acceleration.y)
        errors.append((acceleration - g * ratio).length / (g.length * abs(ratio)))
    }
    try expect(errors.allSatisfy { $0 <= 1e-9 }, "centroid acceleration must be g * weight/inertia: \(measured) vs \(ratios.map { g.y * $0 }), relative \(errors)")
    // Ratio 1 is the unscaled gravity, bitwise.
    var unit = try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [1.0])
    var plain = try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270))
    for _ in 0..<6 {
        _ = unit.step(gravity: g)
        _ = plain.step(gravity: g)
    }
    try expect(stateSnapshot(unit) == stateSnapshot(plain), "weight ratio 1 must equal the unscaled world bitwise")
    // The ratio acts on gravity only: a grab at zero gravity moves a body with ratio 0.1 exactly like ratio 1 (inertia,
    // grab and contact all use the Kernel inertial masses).
    var grabbed = [try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [0.1]), try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [1.0])]
    for k in grabbed.indices {
        grabbed[k].setGrab(GrabConstraint(vertex: 0, target: Vec2(x: 0.01, y: 0.004), compliance: 1e-2), body: 0)
        for _ in 0..<12 { _ = grabbed[k].step(gravity: .zero) }
    }
    try expect(stateSnapshot(grabbed[0]) == stateSnapshot(grabbed[1]), "at zero gravity the weight ratio must not change a grabbed body's motion")
    let grabMoved = grabbed[0].bodies[0].kernel.state.positions[0].x - a.state.positions[0].x
    // (b) Rest on the ground: after settling, the ground reaction equals the weight M g r, not the inertial M g.
    func settle(ratio: Double) throws -> (force: Double, weight: Double, speed: Double, gap: Double) {
        let center = Vec2(x: 0.0, y: 0.005 + 2.0 * hContact)
        let body = try fanKernel(boundary: circle(center: center, radius: 0.005, count: 16), center: center, mu: 60.0, mass: 1e-4, tau: 0.04)
        var resting = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)), weightRatios: [ratio])
        for frame in 0..<240 {
            let result = resting.step(gravity: g)
            try expect(result.stopReason.isSuccess, "ratio \(ratio) frame \(frame) must advance: \(result.stopReason)")
        }
        let layout = resting.makeLayout(bodyIndices: [0])
        let positions = resting.islandPositions(layout: layout, bodyPositions: [resting.bodies[0].kernel.state.positions])
        let force = -resting.groundContact(layout: layout, positions: positions, body: 0, ground: Ground(y: 0.0)).gradient.sorted { $0.key < $1.key }.reduce(0.0) { $0 + $1.value }
        let state = resting.bodies[0].kernel.state
        let mass = state.inverseMasses.reduce(0.0) { $0 + 1.0 / $1 }
        let speed = state.velocities.map(\.length).max()!
        return (force, mass * g.length * ratio, speed, state.positions.map(\.y).min()!)
    }
    let quarter = try settle(ratio: 0.25)
    let full = try settle(ratio: 1.0)
    let quarterError = abs(quarter.force - quarter.weight) / quarter.weight
    let fullError = abs(full.force - full.weight) / full.weight
    try expect(quarterError <= 1e-3 && fullError <= 1e-3 && quarter.gap > 0.0 && full.gap > 0.0, "the resting ground reaction must equal the weight: \(quarter) \(full)")
    print("W34 ratios=\(ratios) t=\(t) centroidAccelerationY=\(measured) expected=\(ratios.map { g.y * $0 }) relativeError=\(errors) unitBitwise=true grabRatioBitwise=true grabMoved=\(grabMoved) restRatio0.25: force=\(quarter.force) weight=\(quarter.weight) rel=\(quarterError) maxSpeed=\(quarter.speed) minGap=\(quarter.gap) restRatio1: force=\(full.force) weight=\(full.weight) rel=\(fullError) maxSpeed=\(full.speed) minGap=\(full.gap)")
}

// MARK: W35 deferred admission of a window without a legal history

private func testW35DeferredWindowAdmission() throws {
    let g = Vec2(x: 0.0, y: -9.80665)
    let radius = 0.005
    let center = Vec2(x: 0.0, y: radius + 2.0 * hContact)
    let body = try fanKernel(boundary: circle(center: center, radius: radius, count: 16), center: center, mu: 60.0, mass: 1e-4, tau: 0.04)
    let configuration = WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0))
    // (a) A window appears around a body resting on the ground, moves left 25 mm in 20 pieces, waits, then moves right
    // 50 mm at 0.3 m/s and pushes the body. Keyframes sit on piece ends (no cut). At the end of piece 3 its right edge
    // passes 0.5h from boundary vertex 3 inside it, so a deferred pair left in the energy would act there.
    let start = WindowRectangle(left: -0.06, right: circle(center: center, radius: radius, count: 16)[3].x + 0.005 + 0.5 * hContact, bottom: -0.01, top: 0.03)
    func shifted(_ dx: Double) -> WindowRectangle { WindowRectangle(left: start.left + dx, right: start.right + dx, bottom: start.bottom, top: start.top) }
    let window = KinematicWindow(radius: 0.0, keyframes: [
        WindowKeyframe(time: 0.0, rectangle: start), WindowKeyframe(time: 20.0 * hSegment, rectangle: shifted(-0.025)),
        WindowKeyframe(time: 34.0 * hSegment, rectangle: shifted(-0.025)), WindowKeyframe(time: 74.0 * hSegment, rectangle: shifted(0.025)),
    ])
    var world = try World(bodies: [body], configuration: configuration)
    var reference = try World(bodies: [body], configuration: configuration)
    let external = try world.insertWindow(window)
    var admission: WorldPairEvent?
    var deferredPieces = 0
    var minimumGap = Double.infinity
    var groundRowsWhileDeferred = 0
    for frame in 0..<48 {
        let result = world.step(gravity: g)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason)")
        let stored = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        try expect(stored.isFinite, "frame \(frame): stored energy must stay finite, \(stored)")
        for segment in result.segments {
            if let event = segment.pairAdmissions.first { admission = event }
            if admission == nil {
                deferredPieces += 1
                groundRowsWhileDeferred = max(groundRowsWhileDeferred, segment.groundRows)
                try expect(segment.outer.allSatisfy { $0.externalRows == 0 }, "frame \(frame): a deferred pair must not enter the Newton energy")
            } else if let gap = segment.minimumExternalGap {
                minimumGap = min(minimumGap, gap)
            }
        }
        if admission == nil {
            _ = reference.step(gravity: g)
            try expect(world.bodies[0].kernel.state.positions == reference.bodies[0].kernel.state.positions && world.bodies[0].kernel.state.velocities == reference.bodies[0].kernel.state.velocities,
                       "frame \(frame): while deferred the body must move bitwise as without the window")
        }
    }
    try expect(world.pairEvents.first.map { !$0.admitted && $0.block == .bodyInsideObstacle && $0.external == external } ?? false,
               "a window around the body must be inserted deferred: \(world.pairEvents)")
    guard let admitted = admission else { throw TestFailure.assertion("the window must be admitted once it has moved clear") }
    let pieceIndex = (admitted.time / hSegment).rounded()
    try expect(pieceIndex == 10 && admitted.energy == 0.0 && world.pairEvents.count == 2, "admission must come at the first strictly legal piece start: piece \(pieceIndex), E \(String(describing: admitted.energy))")
    try expect(groundRowsWhileDeferred > 0, "the ground contact of the body must continue while the window is deferred")
    let pushed = world.bodies[0].kernel.state.positions.map(\.x).min()! - center.x + radius
    try expect(minimumGap > 0.0 && pushed > 0.02 && world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil,
               "after admission the window must push the body without crossing: gap \(minimumGap), pushed \(pushed)")
    // (b) A window appearing legal but within h of a resting body at zero gravity: the pair is admitted at the next piece
    // start and switches on its finite potential E0 at x0, booked as an input; the body is pushed off and the energy it
    // ends with (kinetic plus stored) cannot exceed E0.
    var near: [String] = []
    for gapFraction in [0.5, 1e-3] {
        let free = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4, tau: 0.04)
        let right = -radius - gapFraction * hContact
        let appearing = KinematicWindow(radius: 0.0, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: right - 0.02, right: right, bottom: -0.02, top: 0.02))])
        var close = try World(bodies: [free], configuration: WorldConfiguration(boundaryDrag: .decision270))
        _ = try close.insertWindow(appearing)
        var booked = 0.0
        var gap = Double.infinity
        for frame in 0..<12 {
            let result = close.step(gravity: .zero)
            try expect(result.stopReason.isSuccess, "gap \(gapFraction)h frame \(frame) must advance: \(result.stopReason)")
            booked += result.segments.reduce(0.0) { $0 + $1.admissionEnergy }
            gap = min(gap, result.segments.compactMap(\.minimumExternalGap).min() ?? .infinity)
        }
        let inserted = close.pairEvents[0]
        let admittedNear = close.pairEvents.count == 2 ? close.pairEvents[1] : nil
        let state = close.bodies[0].kernel.state
        let kinetic = zip(state.velocities, state.inverseMasses).reduce(0.0) { $0 + 0.5 * $1.0.lengthSquared / $1.1 }
        let stored = close.storedEnergy(positions: [state.positions])
        let e0 = inserted.energy ?? .nan
        try expect(!inserted.admitted && inserted.block == nil && e0 > 0.0 && e0.isFinite, "gap \(gapFraction)h: a legal window within h must be inserted deferred with finite energy: \(inserted)")
        try expect(admittedNear.map { $0.admitted && $0.time == 0.0 && $0.energy == e0 } ?? false && booked == e0,
                   "gap \(gapFraction)h: admission at the first piece start must book E0: \(String(describing: admittedNear)), booked \(booked)")
        try expect(gap > 0.0 && kinetic + stored <= e0 && centroidVelocity(state).x > 0.0,
                   "gap \(gapFraction)h: the body must be pushed off with no more than the booked energy: KE \(kinetic) + stored \(stored) vs \(e0), gap \(gap)")
        near.append("gap=\(gapFraction)h E0=\(e0) booked=\(booked) endKE=\(kinetic) endStored=\(stored) velocity=\(centroidVelocity(state).x) minGap=\(gap)")
    }
    // (c) and (d) The other two blocks of the runtime admission check, at zero gravity with static windows: (c) a small
    // window wholly inside the body's material (no boundary crossing, no body boundary point inside it), (d) a thin bar
    // across the top of the body that crosses its boundary with no body vertex inside the bar and no bar vertex in the
    // material. Neither may be admitted: the end-state check does not look for either configuration.
    var blocked: [String] = []
    for (name, rectangle, expected) in [
        ("insideMaterial", WindowRectangle(left: -0.001, right: 0.001, bottom: -0.001, top: 0.001), WorldPairBlock.obstacleInsideBodyMaterial),
        ("crossingBar", WindowRectangle(left: -0.01, right: 0.01, bottom: 0.0047, top: 0.0048), WorldPairBlock.boundariesIntersect),
    ] {
        let resting = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4, tau: 0.04)
        var pierced = try World(bodies: [resting], configuration: WorldConfiguration(boundaryDrag: .decision270))
        let k = try pierced.insertWindow(KinematicWindow(radius: 0.0, keyframes: [WindowKeyframe(time: 0.0, rectangle: rectangle)]))
        for frame in 0..<3 {
            let result = pierced.step(gravity: .zero)
            try expect(result.stopReason.isSuccess && result.segments.allSatisfy { $0.pairAdmissions.isEmpty }, "\(name) frame \(frame): the pair must stay deferred: \(result.stopReason)")
        }
        try expect(pierced.pairEvents.count == 1 && pierced.pairEvents[0].block == expected && !pierced.pairAdmitted[0][k],
                   "\(name): the window must be inserted deferred with block \(expected): \(pierced.pairEvents)")
        blocked.append("\(name)=\(expected)")
    }
    print("W35 overlap: inserted=\(world.pairEvents[0].block!) deferredPieces=\(deferredPieces) admittedAtPiece=\(Int(pieceIndex)) admissionEnergy=\(admitted.energy!) groundRowsWhileDeferred=\(groundRowsWhileDeferred) bitwiseWhileDeferred=true minGapAfter=\(minimumGap) pushed=\(pushed); near: \(near.joined(separator: "; ")); blocked: \(blocked.joined(separator: " "))")
}

// MARK: W36 a hole ring pushes a legal body in the hole

private func testW36HoleRingPushesInnerBody() throws {
    let inner = 0.03
    var ring = try annulusKernel(center: .zero, outerRadius: 0.05, innerRadius: inner, count: 24, mu: 60.0)
    ring.state.velocities = Array(repeating: Vec2(x: 0.3, y: 0.0), count: ring.state.positions.count)
    let small = try fanKernel(boundary: circle(center: .zero, radius: 0.012, count: 12), center: .zero, mu: 60.0, mass: 1e-4, tau: 0.04)
    var world = try World(bodies: [ring, small], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let rings = world.bodies[0].kernel.reference.rings
    let hole = rings.first { $0.role == .hole }!.indices
    var contactFrames = 0
    var minimumGap = Double.infinity
    for frame in 0..<60 {
        let result = world.step(gravity: .zero)
        try expect(result.stopReason.isSuccess, "frame \(frame) must advance: \(result.stopReason)")
        let state = world.bodies.map(\.kernel.state.positions)
        let outside = state[1].prefix(12).filter { !World.pointInRing($0, indices: hole, positions: state[0]) }.count
        let inMaterial = state[1].filter { World.pointInMaterial($0, rings: rings, positions: state[0]) }.count
        try expect(outside == 0 && inMaterial == 0, "frame \(frame): the small body must stay in the hole: \(outside) outside, \(inMaterial) in material")
        if result.segments.contains(where: { $0.crossRows > 0 }) { contactFrames += 1 }
        minimumGap = min(minimumGap, result.segments.compactMap(\.minimumCrossGap).min() ?? .infinity)
    }
    let velocity = centroidVelocity(world.bodies[1].kernel.state)
    try expect(contactFrames > 0 && minimumGap > 0.0 && velocity.x > 0.1, "the hole edge must push the small body from inside: \(contactFrames) contact frames, gap \(minimumGap), v \(velocity)")
    print("W36 frames=60 contactFrames=\(contactFrames) minCrossGap=\(minimumGap) innerVelocity=\(velocity) ringVelocity=\(centroidVelocity(world.bodies[0].kernel.state))")
}

// MARK: W37 polyline certificate for a slide past a convex corner

private func testW37PolylineCertificate() throws {
    // Static square obstacle [-0.02, 0] x [-0.02, 0]; its top-right corner is at the origin. A diamond body has its bottom
    // vertex p 1 mm left of the corner at 0.5h above the top face.
    let square = KinematicPolyline(vertices: [Vec2(x: -0.02, y: -0.02), Vec2(x: 0.0, y: -0.02), Vec2(x: 0.0, y: 0.0), Vec2(x: -0.02, y: 0.0)])
    let r = 0.003
    let center = Vec2(x: -0.001, y: 0.5 * hContact + r)
    let start = Vec2(x: -0.003, y: 0.5 * hContact + r)
    let diamond = [Vec2(x: 0.0, y: -r), Vec2(x: r, y: 0.0), Vec2(x: 0.0, y: r), Vec2(x: -r, y: 0.0)].map { center + $0 }
    let body = try fanKernel(boundary: diamond, center: center, mu: 60.0, mass: 1e-4)
    let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [square]))
    let frames = world.committedExternal
    let x0 = body.state.positions
    func moved(_ d: Vec2) -> [Vec2] { x0.map { $0 + d } }
    // x: p 1 mm right of the corner, 1h below the top line (outside the square). The chord crosses the top face at
    // fraction 1/3, 0.33 mm left of the corner; sliding over the corner first and then moving down is contact-free.
    let x = moved(Vec2(x: 0.002, y: -1.5 * hContact))
    let over = moved(Vec2(x: 0.002, y: 0.0))
    try expect(world.endStateViolation([x]) == nil && world.endStateViolation([over]) == nil, "fixture: the end state and the corner state must be legal")
    let chord = world.acceptanceViolation(x0: [x0], x: [x], from: frames, to: frames)
    try expect(chord?.reason == .acceptPathContact, "(a) the chord must cut the corner: \(String(describing: chord?.reason))")
    let around = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[over]])
    try expect(around.violation == nil && around.polylineLegs == 2, "(b) the polyline over the corner must certify x: \(String(describing: around.violation?.reason)), legs \(around.polylineLegs)")
    // (c) First leg straight down into the top face: rejected with the chord violation.
    let down = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[moved(Vec2(x: 0.0, y: -1.5 * hContact))]])
    try expect(down.violation?.reason == .acceptPathContact && down.polylineLegs == 0, "(c) a polyline through the face must be rejected: \(String(describing: down.violation?.reason))")
    // (d) A leg that moves the fan centre below p inverts the triangles on the way (the centre is no boundary point, so
    // only the triangle test sees it).
    var folded = over
    folded[4] = over[0] + Vec2(x: 0.0, y: -0.5 * hContact)
    let fold = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[over], [folded]])
    let foldLeg = world.pathViolation(x0: [over], x: [folded], from: frames, to: frames)
    try expect(foldLeg?.reason == .acceptTriangleInfeasible && fold.violation != nil && fold.polylineLegs == 0, "(d) a polyline leg that inverts triangles must be rejected by the triangle test: leg \(String(describing: foldLeg?.reason)), \(String(describing: fold.violation?.reason))")
    // (e) A contact-free leg to a point from which x is reached only through the face: the last leg to x is checked.
    let back = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[moved(Vec2(x: -0.002, y: 0.0))]])
    try expect(back.violation?.reason == .acceptPathContact, "(e) the leg from the last polyline point to x must be checked: \(String(describing: back.violation?.reason))")
    // (f) Dynamic: the diamond starts 3 mm left of the corner, is pressed onto the top face (gravity 2 g) and slides at
    // 0.5 m/s past the corner, without splits. Every piece must be accepted with positive gaps, and at least one piece
    // is certified by the polyline.
    let sliding = try fanKernel(boundary: diamond.map { $0 + (start - center) }, center: start, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5, y: 0.0), count: x0.count))
    var slide = try World(bodies: [sliding], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [square], maxSplitDepth: 0))
    var certified = 0
    var certifiedLegs: [Int] = []
    var minimumGap = Double.infinity
    var frame = 0
    while slide.bodies[0].kernel.state.positions[0].x < 0.004 {
        frame += 1
        try expect(frame <= 40, "(f) the diamond must pass the corner within 40 frames")
        let result = slide.step(gravity: Vec2(x: 0.0, y: -2.0 * 9.80665))
        try expect(result.stopReason.isSuccess && result.splits == 0, "(f) frame \(frame) must advance without splits: \(result.stopReason)")
        for segment in result.segments where segment.polylineLegs > 0 {
            certified += 1
            // The certified polyline is x0 -> z -> every accepted Newton iterate -> x: one leg per accepted step plus two.
            let accepted = segment.outer.filter { $0.acceptedStepScale > 0.0 }.count
            try expect(segment.polylineLegs == accepted + 2, "(f) frame \(frame): the polyline must pass through every accepted Newton iterate: \(segment.polylineLegs) legs, \(accepted) accepted steps")
            certifiedLegs.append(segment.polylineLegs)
        }
        minimumGap = min(minimumGap, result.segments.compactMap(\.minimumExternalGap).min() ?? .infinity)
    }
    try expect(certified > 0 && minimumGap > 0.0, "(f) the slide past the corner must need the polyline certificate: \(certified) pieces, gap \(minimumGap)")
    // (g) An intermediate iterate can be necessary: with z = x0 the leg z -> x is the chord and cuts the corner, while
    // z -> (iterate over the corner) -> x is certified.
    let seedOnly = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[x0]])
    let seedIterate = world.acceptance(x0: [x0], x: [x], from: frames, to: frames, via: [[x0], [over]])
    try expect(seedOnly.violation?.reason == .acceptPathContact && seedIterate.violation == nil && seedIterate.polylineLegs == 3,
               "(g) z -> x must be rejected and z -> iterate -> x certified: \(String(describing: seedOnly.violation?.reason)), \(String(describing: seedIterate.violation?.reason)) legs \(seedIterate.polylineLegs)")
    // (h) Moving geometry: the square rises 2 mm over the piece. After the seed leg the square stays at W1, so the leg
    // (z, W1) -> (p, W1) must be checked with the square raised; there it runs below the raised corner, while the same
    // leg swept from W0 (square still low) and every other leg are contact-free. The chord cuts the corner as well, so
    // the polyline must be rejected.
    let low = world.externalFrames(offsets: [.zero], time: 0.0, intervals: [])
    let high = world.externalFrames(offsets: [Vec2(x: 0.0, y: 0.002)], time: 0.0, intervals: [])
    func bottomAt(_ q: Vec2) -> [Vec2] { moved(q - x0[0]) }
    let hx0 = bottomAt(Vec2(x: -0.001, y: 0.0001)), hz = bottomAt(Vec2(x: -0.002, y: 0.0022))
    let hp = bottomAt(Vec2(x: 0.0015, y: 0.0007)), hx = bottomAt(Vec2(x: 0.0016, y: 0.0005))
    try expect(world.endStateViolation([hx0], external: low) == nil && [hz, hp, hx].allSatisfy { world.endStateViolation([$0], external: high) == nil },
               "(h) fixture: x0 must be legal at W0 and z, p, x at W1")
    let seedLeg = world.pathViolation(x0: [hx0], x: [hz], from: low, to: high)
    let middleRaised = world.pathViolation(x0: [hz], x: [hp], from: high, to: high)
    let middleSwept = world.pathViolation(x0: [hz], x: [hp], from: low, to: high)
    let lastSwept = world.pathViolation(x0: [hp], x: [hx], from: low, to: high)
    let raisedChord = world.acceptanceViolation(x0: [hx0], x: [hx], from: low, to: high)
    try expect(seedLeg == nil && middleSwept == nil && lastSwept == nil && middleRaised?.reason == .acceptPathContact && raisedChord?.reason == .acceptPathContact,
               "(h) fixture: only the chord and the middle leg at W1 may reach contact: seed \(String(describing: seedLeg?.reason)), middle at W1 \(String(describing: middleRaised?.reason)), swept \(String(describing: middleSwept?.reason)), last swept \(String(describing: lastSwept?.reason)), chord \(String(describing: raisedChord?.reason))")
    let raised = world.acceptance(x0: [hx0], x: [hx], from: low, to: high, via: [[hz], [hp]])
    try expect(raised.violation?.reason == .acceptPathContact && raised.polylineLegs == 0, "(h) a polyline whose later leg crosses the geometry at W1 must be rejected: \(String(describing: raised.violation?.reason)), legs \(raised.polylineLegs)")
    print("W37 chord=\(chord!.reason) event=(t \(chord!.event!.eventFraction)) polylineLegs=\(around.polylineLegs) throughFace=\(down.violation!.reason) invertedLeg=\(foldLeg!.reason) inverted=\(fold.violation!.reason) lastLeg=\(back.violation!.reason) slideFrames=\(frame) certifiedPieces=\(certified) certifiedLegs=\(certifiedLegs) minExternalGap=\(minimumGap) seedOnly=\(seedOnly.violation!.reason) seedIterateLegs=\(seedIterate.polylineLegs) movingMiddleLegAtW1=\(middleRaised!.reason) movingPolyline=\(raised.violation!.reason)")
}

// MARK: W38 path work along the certified path

private func testW38CertifiedPathWork() throws {
    // W37's square, rising by 0.25h over the piece (W0 -> W1); the diamond's bottom vertex p is 0.5h above the top face,
    // 1 mm left of the corner. The certified path keeps the body at x0 while the square rises (leg 1, the only leg with
    // external motion), slides p 2 mm over the corner at W1 and then moves it 1.5h down beside the right face; the chord
    // (x0, W0) -> (x, W1) runs through the corner. The path rule must integrate dE/dW . dW along leg 1, which at fixed x
    // equals E(x0, W1) - E(x0, W0) up to quadrature error (as in W32(b)).
    let square = KinematicPolyline(vertices: [Vec2(x: -0.02, y: -0.02), Vec2(x: 0.0, y: -0.02), Vec2(x: 0.0, y: 0.0), Vec2(x: -0.02, y: 0.0)])
    let r = 0.003
    let center = Vec2(x: -0.001, y: 0.5 * hContact + r)
    let diamond = [Vec2(x: 0.0, y: -r), Vec2(x: r, y: 0.0), Vec2(x: 0.0, y: r), Vec2(x: -r, y: 0.0)].map { center + $0 }
    let body = try fanKernel(boundary: diamond, center: center, mu: 60.0, mass: 1e-4)
    let world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [square]))
    let w0 = world.externalFrames(offsets: [.zero], time: 0.0, intervals: [])
    let w1 = world.externalFrames(offsets: [Vec2(x: 0.0, y: 0.25 * hContact)], time: 0.0, intervals: [])
    let x0 = body.state.positions
    func moved(_ d: Vec2) -> [Vec2] { x0.map { $0 + d } }
    let over = moved(Vec2(x: 0.002, y: 0.0))
    let x = moved(Vec2(x: 0.002, y: -1.5 * hContact))
    let chord = world.acceptanceViolation(x0: [x0], x: [x], from: w0, to: w1)
    let certified = world.acceptance(x0: [x0], x: [x], from: w0, to: w1, via: [[x0], [over]])
    try expect(chord?.reason == .acceptPathContact && certified.violation == nil && certified.polylineLegs == 3,
               "fixture: the chord must reach contact and the polyline certify x: \(String(describing: chord?.reason)), \(String(describing: certified.violation?.reason)), legs \(certified.polylineLegs)")
    let expected = world.externalEnergy(positions: [x0], external: w1, obstacle: 0) - world.externalEnergy(positions: [x0], external: w0, obstacle: 0)
    let h = 1.0 / 240.0
    let alongLeg = world.segmentLedger(x0: [x0], x1: [x], from: w0, to: w1, h: h, polylineSeed: [x0]).path
    let alongChord = world.segmentLedger(x0: [x0], x1: [x], from: w0, to: w1, h: h).path
    try expect(expected > 0.0 && abs(alongLeg - expected) <= 1e-3 * expected,
               "the path rule on the certified leg must equal E(x0,W1)-E(x0,W0): \(alongLeg) vs \(expected)")
    try expect(!(abs(alongChord - expected) <= 0.1 * expected), "fixture: the chord integral must differ from the certified path work: \(alongChord) vs \(expected)")
    // (b) Here the chord meets the moving square itself, so the ledger runs along the seed leg (x0, W0) -> (z, W1) and
    // depends on z: same end points and W0 -> W1, three certified seeds. Each booked value is the integral along its own
    // seed leg; they differ (recorded as a property of the rule, not a physical quantity).
    try expect(world.chordMeetsExternal(x0: [x0], x: [x], from: w0, to: w1, external: 0), "(b) fixture: the chord must meet the moving square")
    let half = moved(Vec2(x: 0.001, y: 0.0))
    var seedValues: [String] = []
    var booked: [Double] = []
    for (name, z, via) in [("x0", x0, [[x0], [over]]), ("over", over, [[over]]), ("half", half, [[half], [over]])] {
        let accepted = world.acceptance(x0: [x0], x: [x], from: w0, to: w1, via: via)
        let value = world.segmentLedger(x0: [x0], x1: [x], from: w0, to: w1, h: h, polylineSeed: [z]).path
        let leg = world.pathExternalWork(x0: [x0], x1: [z], from: w0, to: w1, obstacle: 0)
        try expect(accepted.violation == nil && value == leg, "(b) z=\(name): the certified piece must book the seed-leg integral: \(String(describing: accepted.violation?.reason)), \(value) vs \(leg)")
        booked.append(value)
        seedValues.append("\(name):legs=\(accepted.polylineLegs),work=\(value)")
    }
    try expect(booked.max()! > 1.5 * booked.min()!, "(b) fixture: the seed-leg ledger must depend on z here: \(booked)")
    // (c) A chord rejected only for a cross-body corner cut while a moving wall is in range of the sliding body: the
    // chord never meets the wall, so the ledger is the chord integral for every certified seed (independent of z), and
    // it differs from the seed-leg integral that the earlier rule booked.
    let blockCenter = Vec2(x: -0.01, y: -0.01)
    let block = try fanKernel(boundary: square.vertices, center: blockCenter, mu: 60.0, mass: 1e-4)
    let leftVertex = diamond[3].x
    let wall = KinematicPolyline(vertices: [Vec2(x: leftVertex - 0.008, y: 0.001), Vec2(x: leftVertex - 0.5 * hContact, y: 0.001),
                                            Vec2(x: leftVertex - 0.5 * hContact, y: 0.006), Vec2(x: leftVertex - 0.008, y: 0.006)])
    let pair = try World(bodies: [body, block], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    let v0 = pair.externalFrames(offsets: [.zero], time: 0.0, intervals: [])
    let v1 = pair.externalFrames(offsets: [Vec2(x: 0.25 * hContact, y: 0.0)], time: 0.0, intervals: [])
    let b0 = block.state.positions
    let pairChord = pair.acceptanceViolation(x0: [x0, b0], x: [x, b0], from: v0, to: v1)
    try expect(pairChord?.reason == .acceptPathContact && (pairChord?.event).map { $0.pointOwner >= 0 && $0.edgeOwner >= 0 && $0.pointOwner != $0.edgeOwner } ?? false
               && !pair.chordMeetsExternal(x0: [x0, b0], x: [x, b0], from: v0, to: v1, external: 0),
               "(c) fixture: the chord must be rejected by a cross-body event only: \(String(describing: pairChord?.reason)) \(String(describing: pairChord?.event))")
    let chordValue = pair.segmentLedger(x0: [x0, b0], x1: [x, b0], from: v0, to: v1, h: h).path
    var crossValues: [String] = []
    for (name, z, via) in [("x0", [x0, b0], [[x0, b0], [over, b0]]), ("over", [over, b0], [[over, b0]])] {
        let accepted = pair.acceptance(x0: [x0, b0], x: [x, b0], from: v0, to: v1, via: via)
        let value = pair.segmentLedger(x0: [x0, b0], x1: [x, b0], from: v0, to: v1, h: h, polylineSeed: z).path
        let seedLeg = pair.pathExternalWork(x0: [x0, b0], x1: z, from: v0, to: v1, obstacle: 0)
        try expect(accepted.violation == nil && accepted.polylineLegs > 0 && value == chordValue, "(c) z=\(name): the certified piece must book the chord integral: \(String(describing: accepted.violation?.reason)), \(value) vs \(chordValue)")
        if name == "x0" {
            try expect(!(abs(seedLeg - chordValue) <= 0.1 * abs(chordValue)), "(c) fixture: with z = x0 the seed-leg integral must differ from the chord integral: \(seedLeg) vs \(chordValue)")
        }
        crossValues.append("\(name):legs=\(accepted.polylineLegs),seedLeg=\(seedLeg)")
    }
    try expect(chordValue != 0.0, "(c) fixture: the wall must be in range along the chord: \(chordValue)")
    print("W38 expected=\(expected) certifiedLeg=\(alongLeg) rel=\(abs(alongLeg - expected) / expected) chordIntegral=\(alongChord) legs=\(certified.polylineLegs) | chordMeetsSquare seeds \(seedValues.joined(separator: " ")) | crossBodyOnly chordEvent=(point owner \(pairChord!.event!.pointOwner), edge owner \(pairChord!.event!.edgeOwner)) booked=\(chordValue) \(crossValues.joined(separator: " "))")
}

// MARK: Input schedule, input ledger and damping guard (phase 3 batch P3-0)

private let frameDt = 1.0 / 120.0

private func testW39InputChannels() throws {
    // Target channel: constant before the first knot and after the last, exact at knots, linear between.
    let a = Vec2(x: 0.01, y: -0.02), b = Vec2(x: 0.013, y: -0.018)
    var target = PiecewiseLinearInput(a, at: 0.0)
    try expect(target.value(at: -1.0) == a && target.value(at: 3.0) == a, "a single knot is a constant")
    target.ramp(to: b, from: 0.1, duration: 0.2)
    let middle = target.value(at: 0.2)
    try expect(target.value(at: 0.1) == a && target.value(at: 0.1 + 0.2) == b && target.value(at: 0.05) == a && target.value(at: 0.7) == b,
               "the ramp starts at u(t0) and ends at the commanded value exactly")
    try expect((middle - (a + b) * 0.5).length <= 1e-17, "linear between knots: \(middle)")
    // A new command at t=0.2 starts from the current value (continuity) and drops the old tail.
    target.ramp(to: a, from: 0.2, duration: 0.1)
    try expect(target.value(at: 0.2) == middle && target.value(at: 0.2 + 0.1) == a && target.knots.count == 2, "a later command continues from u(t)")
    var constant = PiecewiseLinearInput(0.25, at: 0.0)
    constant.ramp(to: 0.25, from: 0.0, duration: 1.0)
    try expect([0.0, 0.3, 0.7, 1.0].allSatisfy { constant.value(at: $0) == 0.25 }, "equal knots give the value bitwise")
    // Rate channel: exact integral; any split sums to the whole; zero outside the interval.
    var rate = PiecewiseConstantRateInput()
    try expect(rate.integral(from: 0.0, to: 1.0) == 0.0, "an empty rate channel is zero")
    rate.set(rate: 12.0, from: 0.1, to: 0.3)
    let whole = rate.integral(from: 0.0, to: 1.0)
    let cuts = [0.0, 0.1, 0.1375, 0.2, 0.25, 0.3, 0.9]
    let pieces = zip(cuts, cuts.dropFirst()).map { rate.integral(from: $0, to: $1) }
    try expect(abs(whole - 2.4) <= 1e-15 && abs(pieces.reduce(0.0, +) - whole) <= 4e-16 && rate.integral(from: 0.3, to: 0.9) == 0.0,
               "piecewise constant rate integrates exactly: whole \(whole) pieces \(pieces)")
    // Commands in a World: a target move of the same grab is scheduled (the Kernel keeps its target until the step);
    // a new grab, a changed vertex and a release act at once; hold mode acts at once.
    let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-3, fillScale: (0.6, 1.4))
    let start = body.state.positions[0]
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    world.setGrab(GrabConstraint(vertex: 0, target: start, compliance: 0.1), body: 0)
    try expect(world.bodies[0].kernel.grab?.target == start && world.inputs.grabTargets[0] != nil, "a new grab acts at once")
    let moved = start + Vec2(x: 0.002, y: 0.0)
    world.setGrab(GrabConstraint(vertex: 0, target: moved, compliance: 0.1), body: 0)
    world.setFill(0.6, body: 0)
    try expect(world.bodies[0].kernel.grab?.target == start && world.bodies[0].kernel.fill == 0.5 && world.inputs.pendingGrabTargets[0] == moved && world.inputs.pendingFills[0] == 0.6,
               "a target move and a fill level wait for the frame start")
    let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.segments.map(\.inputTime) == [0.5 * frameDt, frameDt] && world.inputTime == world.time,
               "pieces commit their end input time: \(result.segments.map(\.inputTime))")
    let targets = result.segments.map { $0.grabTargets[0]! }
    try expect((targets[0] - (start + moved) * 0.5).length <= 1e-17 && targets[1] == moved && world.bodies[0].kernel.grab?.target == moved,
               "each piece takes the target at its end: \(targets)")
    let fills = result.segments.map { $0.fills[0] }
    try expect(abs(fills[0] - 0.55) <= 1e-15 && abs(fills[1] - 0.6) <= 1e-15, "fill advances by the integrated rate: \(fills)")
    // Readings of the last piece against the committed state: grab force (u1 - x1_v)/c and cavity residual A(x1) - A_goal(f1),
    // with the area summed over the ring and the goal taken from the fill curve.
    let x1 = world.bodies[0].kernel.state.positions
    let xMiddle = world.bodies[0].kernel.state.previousPositions
    let forceExpected = (moved - x1[0]) / 0.1
    let ring = world.bodies[0].kernel.reference.rings[0].indices
    let goal = world.bodies[0].kernel.reference.fillCurve.area(at: 0.6)
    let residualExpected = Geometry.signedArea(positions: x1, indices: ring) - goal
    let residualAtStart = Geometry.signedArea(positions: xMiddle, indices: ring) - goal
    let areaTolerance = 1e-12 * goal
    try expect((result.segments[1].grabForces[0]! - forceExpected).length <= 1e-12 * forceExpected.length && result.segments[0].grabForces[0] != nil,
               "grabForces must be (u1 - x1_v)/c: \(result.segments[1].grabForces[0]!) vs \(forceExpected)")
    try expect(abs(result.segments[1].areaResiduals[0] - residualExpected) <= areaTolerance && abs(residualAtStart - residualExpected) >= 1e3 * areaTolerance,
               "areaResiduals must be A(x1) - A_goal(f1): \(result.segments[1].areaResiduals[0]) vs \(residualExpected) (at the piece start \(residualAtStart))")
    try expect(!world.inputs.grabSwitched[0], "a committed piece books the recorded grab event")
    world.setGrab(GrabConstraint(vertex: 3, target: world.bodies[0].kernel.state.positions[3], compliance: 0.1), body: 0)
    try expect(world.bodies[0].kernel.grab?.vertex == 3 && world.inputs.pendingGrabTargets[0] == nil && world.inputs.grabSwitched[0], "a changed vertex acts at once")
    let vertexTarget = world.bodies[0].kernel.state.positions[3]
    world.setGrab(GrabConstraint(vertex: 3, target: vertexTarget, compliance: 0.2), body: 0)
    try expect(world.bodies[0].kernel.grab?.compliance == 0.2 && world.bodies[0].kernel.grab?.target == vertexTarget && world.inputs.pendingGrabTargets[0] == nil
               && world.inputs.switchedGrabs[0]?.compliance == 0.2, "a changed compliance acts at once")
    world.setGrab(nil, body: 0)
    try expect(world.bodies[0].kernel.grab == nil && world.inputs.grabTargets[0] == nil && world.inputs.grabSwitched[0] && world.inputs.switchedGrabs[0] == nil, "a release acts at once")
    let regrabTarget = vertexTarget + Vec2(x: 5e-4, y: 0.0)
    world.setGrab(GrabConstraint(vertex: 3, target: regrabTarget, compliance: 0.2), body: 0)
    try expect(world.bodies[0].kernel.grab?.target == regrabTarget && world.inputs.pendingGrabTargets[0] == nil && world.inputs.switchedGrabs[0]?.target == regrabTarget,
               "a release and a regrab before the next piece are one recorded event that ends at the regrab")
    var held = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: true))
    held.setGrab(GrabConstraint(vertex: 0, target: start, compliance: 0.1), body: 0)
    held.setGrab(GrabConstraint(vertex: 0, target: moved, compliance: 0.1), body: 0)
    held.setFill(0.6, body: 0)
    try expect(held.bodies[0].kernel.grab?.target == moved && held.bodies[0].kernel.fill == 0.6 && held.inputs.pendingGrabTargets[0] == nil, "hold mode acts at once")
    print("W39 rampMiddle=(\(middle.x),\(middle.y)) rateWhole=\(whole) splitSum=\(pieces.reduce(0.0, +)) pieceTargets=\(targets.map { [$0.x, $0.y] }) pieceFills=\(fills) inputTime=\(world.inputTime) grabForce=(\(forceExpected.x),\(forceExpected.y)) areaResidual=\(residualExpected) areaResidualAtPieceStart=\(residualAtStart)")
}

/// Fan disc whose cavity goal moves with fill (deflated 0.6 A, max 1.4 A), shared-cavity, tau 0.04.
private func inflatingFan(mass: Double = 1e-3, mu: Double = 1.0, airDrag: Double = 0.0) throws -> Kernel {
    try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: mu, mass: mass, airDrag: airDrag, tau: 0.04, fillScale: (0.6, 1.4))
}

/// Fan disc with a fill-dependent inflation reference (deflated 0.8x, normal, max 1.1x about the centre) and per-triangle
/// cavity goals, tau 0.04: the material reference, the shared-cavity goal and the 271 material dissipation all move with
/// the fill, and the reference has a slope kink at f = 0.5 (area slope 0.72 A below, 0.42 A above).
private func referenceFan(mass: Double = 1e-2, mu: Double = 60.0, airDrag: Double = 1e-2) throws -> Kernel {
    let positions = circle(center: .zero, radius: 0.005, count: 16) + [Vec2.zero]
    let c = positions.count - 1
    let deflated = positions.map { $0 * 0.8 }
    let maximum = positions.map { $0 * 1.1 }
    let triangles = try (0..<c).map { i in
        try TriangleShapeConstraint(i0: i, i1: (i + 1) % c, i2: c, referencePositions: positions, shearModulusMu2D: mu)
    }
    let areas = try (0..<c).map { i -> TriangleAreaConstraint in
        let indices = [i, (i + 1) % c, c]
        return try TriangleAreaConstraint(
            i0: i, i1: (i + 1) % c, i2: c, deflatedArea: Geometry.signedArea(positions: deflated, indices: indices),
            normalArea: Geometry.signedArea(positions: positions, indices: indices), maxArea: Geometry.signedArea(positions: maximum, indices: indices)
        )
    }
    let reference = ReferenceShape(
        restPositions: positions, rings: [Ring(indices: Array(0..<c), role: .outer)], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(
            deflatedArea: areas.reduce(0.0) { $0 + $1.deflatedArea }, normalArea: areas.reduce(0.0) { $0 + $1.normalArea },
            maxArea: areas.reduce(0.0) { $0 + $1.maxArea }
        ),
        neck: nil, triangleConstraints: triangles, triangleAreaConstraints: areas,
        inflationReferenceGeometry: InflationReferenceGeometry(deflatedPositions: deflated, normalPositions: positions, maxPositions: maximum)
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / mass, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04)
    )
}

/// Ledger of a single-body run from its current state: `command` issues the frame-start commands of frame n = 1...frames.
/// Returns the residual Delta KE + Delta Pi + dissipation - input, the booked input, the sum of |input| over the pieces
/// and the balance without the input.
private func ledgerRun(_ world: inout World, frames: Int, substeps: Int, gravity: Vec2 = .zero, command: (inout World, Int) -> Void) throws -> (residual: Double, input: Double, scale: Double, balance: Double) {
    let masses = world.bodies[0].kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }
    func kinetic(_ world: World) -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
    let kinetic0 = kinetic(world)
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var dissipation = 0.0
    var input = 0.0
    var scale = 0.0
    for frame in 1...frames {
        command(&world, frame)
        let step = world.step(dt: frameDt, substeps: substeps, gravity: gravity)
        try expect(step.stopReason.isSuccess, "ledger run substeps \(substeps) frame \(frame): \(step.stopReason)")
        for segment in step.segments {
            dissipation += segment.dragDissipation + segment.materialDissipation
            input += segment.gasInputWork + segment.handWork
            scale += abs(segment.gasInputWork) + abs(segment.handWork)
        }
    }
    let balance = kinetic(world) - kinetic0 + (world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0) + dissipation
    return (balance - input, input, scale, balance)
}

/// Stored energy of body 0 of `world` at `positions` with its Kernel moved to `fill` (grab removed): the E of the ledger's
/// Delta Pi, evaluated through `World.storedEnergy`.
private func storedAtFill(_ world: World, positions: [Vec2], fill: Double) throws -> Double {
    var probe = world.bodies[0].kernel
    probe.setGrab(nil)
    probe.setFill(fill)
    probe.updateActiveInflationReference(mode: world.configuration.inflationReferenceMode)
    return try World(bodies: [probe], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: true)).storedEnergy(positions: [positions])
}

private func testW40RampWithoutCommandsEqualsHold() throws {
    // Constant inputs: the ramp schedule and the zero-order hold commit bitwise the same states, with zero input work.
    func run(hold: Bool, recommand: Bool) throws -> (snapshot: [String], work: Double) {
        var body = try inflatingFan(airDrag: 1e-2)
        body.setGrab(GrabConstraint(vertex: 2, target: body.state.positions[2] + Vec2(x: 0.001, y: 0.0), compliance: 0.1))
        body.setFill(0.55)
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: hold))
        var work = 0.0
        for _ in 0..<6 {
            if recommand {
                world.setFill(0.55, body: 0)
                world.setGrab(world.bodies[0].kernel.grab, body: 0)
            }
            let result = world.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81))
            try expect(result.stopReason.isSuccess, "constant-input run must advance: \(result.stopReason)")
            work += result.segments.reduce(0.0) { $0 + abs($1.gasInputWork) + abs($1.handWork) }
        }
        return (stateSnapshot(world) + ["\(world.inputTime.bitPattern)"], work)
    }
    let held = try run(hold: true, recommand: false)
    let ramp = try run(hold: false, recommand: false)
    let recommanded = try run(hold: false, recommand: true)
    try expect(held.snapshot == ramp.snapshot && ramp.snapshot == recommanded.snapshot, "constant inputs must commit bitwise the same state in both modes")
    try expect(held.work == 0.0 && ramp.work == 0.0 && recommanded.work == 0.0, "constant inputs book no input work")
    print("W40 frames=6 substeps=2 holdEqualsRamp=true recommandedEqualsRamp=true inputWork=\(ramp.work)")
}

/// End positions of one frame solved with k substeps; `command` issues the frame-start commands.
private func splitSeries(hold: Bool, make: () throws -> Kernel, command: (inout World) -> Void) throws -> [Int: [Vec2]] {
    var result: [Int: [Vec2]] = [:]
    for k in [1, 2, 4, 8, 64] {
        var world = try World(bodies: [try make()], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: hold))
        command(&world)
        let step = world.step(dt: frameDt, substeps: k, gravity: .zero)
        try expect(step.stopReason.isSuccess && step.splits == 0, "k=\(k) hold=\(hold) must advance unsplit: \(step.stopReason)")
        result[k] = world.bodies[0].kernel.state.positions
    }
    return result
}

private func testW41RampSplitConsistency() throws {
    // Design 0.6 R-P3-0b: with the reference the 64-substep ramp solution of one frame, the ramp end states of 1, 2, 4, 8
    // substeps converge to first order (adjacent ratios 1.6-2.4); the zero-order hold stays O(frame) away (all adjacent
    // ratios < 1.3). One piece takes u(t1) in both modes, so k=1 is the same state bitwise. Both bands depend on the
    // fixture's regime: in the first-order relaxation limit x' = (u - x)/tau the ramp ratios are 2.03, 2.07, 2.14 and the
    // hold ratios 1.0; in the inertial soft-oscillator limit x'' = w^2 (u - x) they are 2.54, 2.36, 2.31 and 1.43, 1.28,
    // 1.16, outside both bands at k=1. These fixtures lie between the two limits.
    func distance(_ a: [Vec2], _ b: [Vec2]) -> Double { sqrt(zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1).lengthSquared }) }
    var report: [String] = []
    func check(_ label: String, make: () throws -> Kernel, command: (inout World) -> Void) throws {
        let ramp = try splitSeries(hold: false, make: make, command: command)
        let hold = try splitSeries(hold: true, make: make, command: command)
        let reference = ramp[64]!
        let rampErrors = [1, 2, 4, 8].map { distance(ramp[$0]!, reference) }
        let holdErrors = [1, 2, 4, 8].map { distance(hold[$0]!, reference) }
        let rampRatios = zip(rampErrors, rampErrors.dropFirst()).map { $0 / $1 }
        let holdRatios = zip(holdErrors, holdErrors.dropFirst()).map { $0 / $1 }
        try expect(rampRatios.allSatisfy { $0 >= 1.6 && $0 <= 2.4 }, "\(label): ramp split must converge to first order: errors \(rampErrors) ratios \(rampRatios)")
        try expect(ramp[1]! == hold[1]!, "\(label): a single piece takes u(t1) in both modes")
        try expect(holdRatios.allSatisfy { $0 < 1.3 }, "\(label): the zero-order hold must not converge to the ramp: errors \(holdErrors) ratios \(holdRatios)")
        report.append("\(label): rampErrors=\(rampErrors) rampRatios=\(rampRatios) holdErrors=\(holdErrors) holdRatios=\(holdRatios) hold64=\(distance(hold[64]!, reference)) displacement64=\(distance(reference, try make().state.positions))")
    }
    let disc = { try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-2, tau: 0.04) }
    let grabStart = try disc().state.positions[0]
    try check("grab", make: {
        var body = try disc()
        body.setGrab(GrabConstraint(vertex: 0, target: grabStart, compliance: 0.1))
        return body
    }, command: { $0.setGrab(GrabConstraint(vertex: 0, target: grabStart + Vec2(x: 0.003, y: 0.0), compliance: 0.1), body: 0) })
    try check("fill", make: { try inflatingFan() }, command: { $0.setFill(0.6, body: 0) })
    print("W41 " + report.joined(separator: " | "))
}

private func testW42InputTimeAtomicity() throws {
    // (i) A failed piece leaves the committed input time, fill and grab target and keeps the laid-out command (W16 squeeze).
    let thickness = 1e-3
    let length = 0.01
    let rail0 = (0...4).map { Vec2(x: Double($0) * length / 4.0, y: 0.0) }
    let rail1 = rail0.map { $0 + Vec2(x: 0.0, y: thickness) }
    var strip = try stripKernel(rail0: rail0, rail1: rail1)
    let grabStart = strip.state.positions[0]
    strip.setGrab(GrabConstraint(vertex: 0, target: grabStart, compliance: 1.0))
    let gap = 0.5 * hContact
    let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: 1.5))
    let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: thickness + gap, y1: thickness + gap + 0.01, velocity: Vec2(x: 0.0, y: -1.5))
    var world = try World(bodies: [strip], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [lower, upper]))
    let commanded = grabStart + Vec2(x: 0.001, y: 0.0)
    world.setFill(0.7, body: 0)
    world.setGrab(GrabConstraint(vertex: 0, target: commanded, compliance: 1.0), body: 0)
    let before = stateSnapshot(world)
    let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
    guard let failure = result.failure else { throw TestFailure.assertion("the squeeze must fail") }
    try expect(result.stopReason == .seedInfeasible && failure.splitDepth == 3, "fixture: seed infeasible at depth 3: \(result.stopReason) depth \(failure.splitDepth)")
    try expect(stateSnapshot(world) == before && world.inputTime == 0.0 && world.inputStartFills == [0.5] && world.bodies[0].kernel.grab?.target == grabStart,
               "a failed piece must not advance the input time, the fill or the grab target: inputTime \(world.inputTime)")
    let pieceFill = 0.5 + 0.2 / 8.0
    let pieceTarget = grabStart + Vec2(x: 0.001 / 8.0, y: 0.0)
    try expect(failure.inputTime == 0.0 && abs(failure.inputFills[0] - pieceFill) <= 1e-15 && (failure.inputGrabs[0]!.target - pieceTarget).length <= 1e-18,
               "the frozen record must carry the inputs of the failed piece end: fill \(failure.inputFills[0]) target \(failure.inputGrabs[0]!.target)")
    let remaining = world.inputs.fillRates[0].integral(from: world.inputTime, to: hSegment)
    try expect(abs(remaining - 0.2) <= 1e-15 && world.inputs.grabTarget(body: 0, at: hSegment) == commanded, "the command must stay scheduled: fill \(remaining)")
    // (ii) A successful split (W22): every half takes its own end input and the halves accumulate to the frame end.
    let radius = 0.005
    var body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    let start = body.state.positions[4]
    body.setGrab(GrabConstraint(vertex: 4, target: start, compliance: 1.0))
    let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0), stop: hSegment)
    var split = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    let end = start + Vec2(x: 0.0, y: 0.002)
    split.setGrab(GrabConstraint(vertex: 4, target: end, compliance: 1.0), body: 0)
    split.setFill(0.6, body: 0)
    let halves = split.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(halves.stopReason.isSuccess && halves.splits == 1 && halves.segments.map(\.h) == [0.5 * hSegment, 0.5 * hSegment], "fixture: one successful split: \(halves.stopReason) \(halves.segments.map(\.h))")
    let fills = halves.segments.map { $0.fills[0] }
    let targets = halves.segments.map { $0.grabTargets[0]! }
    try expect(halves.segments.map(\.inputTime) == [0.5 * hSegment, hSegment] && split.inputTime == split.time && split.time == hSegment,
               "the halves must commit their own end input times and reach the frame end: \(halves.segments.map(\.inputTime))")
    try expect(abs(fills[0] - 0.55) <= 1e-15 && abs(fills[1] - 0.6) <= 1e-15 && abs(split.bodies[0].kernel.fill - 0.6) <= 1e-15,
               "each half must take the fill at its own end: \(fills)")
    try expect((targets[0] - (start + end) * 0.5).length <= 1e-18 && (targets[1] - end).length <= 1e-18, "each half must take the target at its own end: \(targets)")
    // (iii) The laid-out command survives a failure and is continued: without splits the whole piece fails; two half frames
    // without a new command then advance the rest of the same ramp from the committed input time, bitwise like (ii).
    var resumed = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], maxSplitDepth: 0))
    resumed.setGrab(GrabConstraint(vertex: 4, target: end, compliance: 1.0), body: 0)
    resumed.setFill(0.6, body: 0)
    let unsplit = resumed.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(unsplit.failure != nil && unsplit.segments.isEmpty && resumed.inputTime == 0.0, "fixture: the unsplit piece must fail: \(unsplit.stopReason)")
    var resumedSegments: [WorldSegmentDiagnostic] = []
    for _ in 0..<2 {
        let half = resumed.step(dt: 0.5 * hSegment, substeps: 1, gravity: .zero)
        try expect(half.stopReason.isSuccess && half.splits == 0, "a half frame without a new command must advance: \(half.stopReason)")
        resumedSegments += half.segments
    }
    let resumedFills = resumedSegments.map { $0.fills[0] }
    let resumedTargets = resumedSegments.map { $0.grabTargets[0]! }
    try expect(resumedFills == fills && resumedTargets == targets && stateSnapshot(resumed) == stateSnapshot(split) && resumed.inputTime == split.inputTime,
               "after the failure the pieces must continue the laid-out ramp: fills \(resumedFills) targets \(resumedTargets.map { [$0.x, $0.y] })")
    print("W42 failed: reason=\(result.stopReason) depth=\(failure.splitDepth) inputTime=\(world.inputTime) pieceFill=\(failure.inputFills[0]) pieceTarget=(\(failure.inputGrabs[0]!.target.x),\(failure.inputGrabs[0]!.target.y)) scheduledFill=\(remaining) | split: h=\(halves.segments.map(\.h)) inputTimes=\(halves.segments.map(\.inputTime)) fills=\(fills) targets=\(targets.map { [$0.x, $0.y] }) | resumed after \(unsplit.stopReason): fills=\(resumedFills) equalsSplit=true")
}

private func testW43InputLedger() throws {
    // (i) Booked values against an independent evaluation at the committed x1 (real round asset: the inflation reference
    // moves the cavity goal and the material energy with the fill). Grab: ((u1 - x1)/c).(u1 - u0) in closed form; fill: a
    // central difference of World.storedEnergy (the E of the ledger's Delta Pi) with the Kernel at f1 +- 1e-5, times df.
    // The derivative of the whole incremental potential, which adds the fill dependence of the 271 material dissipation
    // D_mat(x1; x0), is a different quantity and must be told apart.
    let asset = try loadAsset("round")
    let original = try assetKernel(asset, airDrag: 1e-2)
    let grabVertex = asset.rings[0].indices.max { original.state.positions[$0].x < original.state.positions[$1].x }!
    var kernel = original
    let grabStart = kernel.state.positions[grabVertex]
    let c = 1e-2
    kernel.setGrab(GrabConstraint(vertex: grabVertex, target: grabStart, compliance: c))
    kernel.setFill(0.52)
    var world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: .decision270))
    _ = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let grabEnd = grabStart + Vec2(x: 0.004, y: 0.001)
    world.setGrab(GrabConstraint(vertex: grabVertex, target: grabEnd, compliance: c), body: 0)
    world.setFill(0.53, body: 0)
    let committed = world
    let result = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    try expect(result.stopReason.isSuccess && result.segments.count == 1, "round step must advance: \(result.stopReason)")
    let piece = result.segments[0]
    let x0 = world.bodies[0].kernel.state.previousPositions
    let x1 = world.bodies[0].kernel.state.positions
    let du = grabEnd - grabStart
    let handExpected = Vec2.dot((grabEnd - x1[grabVertex]) / c, du)
    try expect(abs(piece.handWork - handExpected) <= 1e-12 * abs(handExpected), "handWork must be ((u1-x1)/c).du: \(piece.handWork) vs \(handExpected)")
    // The design 0.4 difference E(x1;u1) - E(x1;u0) is this minus |du|^2/(2c) exactly.
    let handDifference = ((x1[grabVertex] - grabEnd).lengthSquared - (x1[grabVertex] - grabStart).lengthSquared) / (2.0 * c)
    try expect(abs(handDifference - (handExpected - du.lengthSquared / (2.0 * c))) <= 1e-12 * du.lengthSquared / c, "difference and derivative rules must differ by |du|^2/(2c)")
    func stored(fill: Double) throws -> Double { try storedAtFill(committed, positions: x1, fill: fill) }
    func incrementalPotential(fill: Double) throws -> Double {
        var probe = committed.bodies[0].kernel
        probe.setGrab(nil)
        probe.setFill(fill)
        probe.updateActiveInflationReference(mode: committed.configuration.inflationReferenceMode)
        let probeWorld = try World(bodies: [probe], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: true))
        let layout = probeWorld.makeLayout(bodyIndices: [0])
        let positions = probeWorld.islandPositions(layout: layout, bodyPositions: [x1])
        return probeWorld.assemble(layout: layout, positions: positions, substepStart: [x0], inertialTarget: [x1], h: frameDt).system.energy
    }
    let central = (try stored(fill: 0.53 + 1e-5) - (try stored(fill: 0.53 - 1e-5))) / 2e-5
    let gasExpected = central * (0.53 - 0.52)
    let withDissipation = (try incrementalPotential(fill: 0.53 + 1e-5) - (try incrementalPotential(fill: 0.53 - 1e-5))) / 2e-5 * (0.53 - 0.52)
    try expect(abs(piece.gasInputWork - gasExpected) <= 1e-6 * abs(gasExpected), "gasInputWork must be (dE/df)(x1;f1) df: \(piece.gasInputWork) vs \(gasExpected)")
    try expect(abs(withDissipation - gasExpected) >= 1e2 * 1e-6 * abs(gasExpected), "fixture: the D_mat fill term must be resolved: \(withDissipation) vs \(gasExpected)")
    // (ii) Finite differences: the difference quotients (E(x1;f1) - E(x1;f1-d))/d tend to the booked derivative with an
    // O(d) error; at d = df they are the design 0.4 difference rule.
    let booked = piece.gasInputWork / (0.53 - 0.52)
    let phi1 = try stored(fill: 0.53)
    let steps = [1e-2, 1e-3, 1e-4]
    let quotients = try steps.map { (phi1 - (try stored(fill: 0.53 - $0))) / $0 }
    let errors = quotients.map { abs($0 - booked) / abs(booked) }
    try expect(errors[0] / errors[1] >= 7.0 && errors[0] / errors[1] <= 13.0 && errors[1] / errors[2] >= 7.0 && errors[1] / errors[2] <= 13.0,
               "difference quotients must converge to the booked derivative at first order: errors \(errors)")
    // (iii) Ledger closure under refinement: ramp commands of fill and grab over 12 frames; with the input work the
    // residual Delta KE + Delta Pi + dissipation - input is first-order numerical dissipation.
    func run(substeps: Int) throws -> (residual: Double, input: Double, withoutInput: Double) {
        var body = try inflatingFan(mass: 1e-2, mu: 60.0, airDrag: 1e-2)
        let start = body.state.positions[0]
        body.setGrab(GrabConstraint(vertex: 0, target: start, compliance: 0.1))
        var ledgerWorld = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
        let masses = ledgerWorld.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
        func kinetic() -> Double { zip(ledgerWorld.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
        let stored0 = ledgerWorld.storedEnergy(positions: ledgerWorld.bodies.map(\.kernel.state.positions))
        var dissipation = 0.0
        var input = 0.0
        for frame in 1...12 {
            ledgerWorld.setFill(0.5 + 0.01 * Double(frame), body: 0)
            ledgerWorld.setGrab(GrabConstraint(vertex: 0, target: start + Vec2(x: 5e-4 * Double(frame), y: 0.0), compliance: 0.1), body: 0)
            let step = ledgerWorld.step(dt: frameDt, substeps: substeps, gravity: .zero)
            try expect(step.stopReason.isSuccess, "ledger run substeps \(substeps) frame \(frame): \(step.stopReason)")
            for segment in step.segments {
                dissipation += segment.dragDissipation + segment.materialDissipation
                input += segment.gasInputWork + segment.handWork
            }
        }
        let stored1 = ledgerWorld.storedEnergy(positions: ledgerWorld.bodies.map(\.kernel.state.positions))
        let balance = kinetic() + (stored1 - stored0) + dissipation
        return (balance - input, input, balance)
    }
    let coarse = try run(substeps: 8)
    let fine = try run(substeps: 16)
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * abs(fine.input), "with the input work the residual must be first order: ratio \(ratio) extrapolated \(extrapolated) of input \(fine.input)")
    try expect(abs(fine.withoutInput) >= 10.0 * abs(fine.residual), "without the input work the balance must not close: \(fine.withoutInput) vs residual \(fine.residual)")
    // (iii-b) The same closure on a fan whose inflation reference moves with the fill (material energy and cavity goal):
    // fill 0.5 -> 0.56 over 12 frames.
    func referenceRun(substeps: Int) throws -> (residual: Double, input: Double, scale: Double, balance: Double) {
        var fan = try World(bodies: [try referenceFan()], configuration: WorldConfiguration(boundaryDrag: .decision270))
        return try ledgerRun(&fan, frames: 12, substeps: substeps) { world, frame in world.setFill(0.5 + 0.005 * Double(frame), body: 0) }
    }
    let referenceCoarse = try referenceRun(substeps: 8)
    let referenceFine = try referenceRun(substeps: 16)
    let referenceRatio = referenceCoarse.residual / referenceFine.residual
    let referenceExtrapolated = 2.0 * referenceFine.residual - referenceCoarse.residual
    try expect(referenceRatio >= 1.8 && referenceRatio <= 2.2 && abs(referenceExtrapolated) <= 0.01 * abs(referenceFine.input),
               "moving reference: the residual must be first order: ratio \(referenceRatio) extrapolated \(referenceExtrapolated) of input \(referenceFine.input)")
    try expect(abs(referenceFine.balance) >= 10.0 * abs(referenceFine.residual), "moving reference: without the input work the balance must not close")
    // (v) A piece that ends at the reference kink f = 0.5, from above and from below: the booked derivative is the one-sided
    // derivative of the stored energy on the piece's own side (second-order stencil with step 1e-5), not the other side's.
    var kinkReport: [String] = []
    for startFill in [0.55, 0.45] {
        var world = try World(bodies: [try referenceFan()], configuration: WorldConfiguration(boundaryDrag: .decision270))
        world.setFill(startFill, body: 0)
        try expect(world.step(dt: frameDt, substeps: 1, gravity: .zero).stopReason.isSuccess, "kink fixture: first frame")
        let f0 = world.bodies[0].kernel.fill
        world.setFill(0.5, body: 0)
        let before = world
        let step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        try expect(step.stopReason.isSuccess, "kink fixture: the piece to f = 0.5 must advance")
        let f1 = step.segments[0].fills[0]
        let positions = world.bodies[0].kernel.state.positions
        func oneSided(_ side: Double) throws -> Double {
            let e = 1e-5 * side
            return (-3.0 * (try storedAtFill(before, positions: positions, fill: f1)) + 4.0 * (try storedAtFill(before, positions: positions, fill: f1 + e))
                - (try storedAtFill(before, positions: positions, fill: f1 + 2.0 * e))) / (2.0 * e)
        }
        let ownSide = startFill > 0.5 ? 1.0 : -1.0
        let expected = try oneSided(ownSide) * (f1 - f0)
        let otherSide = try oneSided(-ownSide) * (f1 - f0)
        try expect(abs(f1 - 0.5) <= 1e-15 && abs(step.segments[0].gasInputWork - expected) <= 1e-6 * abs(expected),
                   "kink from \(startFill): gasInputWork must be the own-side derivative: \(step.segments[0].gasInputWork) vs \(expected)")
        try expect(abs(otherSide - expected) >= 0.1 * abs(expected), "kink fixture from \(startFill): the two sides must differ: \(otherSide) vs \(expected)")
        kinkReport.append("from \(startFill): booked=\(step.segments[0].gasInputWork) ownSide=\(expected) otherSide=\(otherSide)")
    }
    // (iv) A stiff grab (default compliance 2e-5 m/N) tracking a target at 0.2 m/s: the residual is implicit-Euler
    // dissipation (<= 0, small against the input); the difference rule would add |du|^2/(2c) per piece and book the drag
    // as negative work.
    var stiffBody = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-3, airDrag: 1e-2, tau: 0.04)
    let stiffStart = stiffBody.state.positions[0]
    let stiffCompliance = PrototypeDefaults.grabCompliance
    stiffBody.setGrab(GrabConstraint(vertex: 0, target: stiffStart, compliance: stiffCompliance))
    var stiff = try World(bodies: [stiffBody], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let stiffMasses = stiff.bodies[0].kernel.state.inverseMasses.map { 1.0 / $0 }
    let stiffStored0 = stiff.storedEnergy(positions: stiff.bodies.map(\.kernel.state.positions))
    var stiffDissipation = 0.0
    var stiffInput = 0.0
    var differenceExcess = 0.0
    var previousTarget = stiffStart
    for frame in 1...24 {
        stiff.setGrab(GrabConstraint(vertex: 0, target: stiffStart + Vec2(x: 0.2 * frameDt * Double(frame), y: 0.0), compliance: stiffCompliance), body: 0)
        let step = stiff.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(step.stopReason.isSuccess, "stiff grab frame \(frame): \(step.stopReason)")
        for segment in step.segments {
            stiffDissipation += segment.dragDissipation + segment.materialDissipation
            stiffInput += segment.handWork
            differenceExcess += (segment.grabTargets[0]! - previousTarget).lengthSquared / (2.0 * stiffCompliance)
            previousTarget = segment.grabTargets[0]!
        }
    }
    let stiffKinetic = zip(stiff.bodies[0].kernel.state.velocities, stiffMasses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared }
    let stiffResidual = stiffKinetic + (stiff.storedEnergy(positions: stiff.bodies.map(\.kernel.state.positions)) - stiffStored0) + stiffDissipation - stiffInput
    try expect(stiffInput > 0.0 && stiffResidual <= 1e-9 * stiffInput && abs(stiffResidual) <= 0.5 * stiffInput,
               "stiff grab: the input must be positive and the residual numerical dissipation: input \(stiffInput) residual \(stiffResidual)")
    try expect(differenceExcess >= 10.0 * stiffInput, "fixture: the difference rule must be dominated by |du|^2/(2c): \(differenceExcess) vs \(stiffInput)")
    print("W43 round: handWork=\(piece.handWork) expected=\(handExpected) differenceRule=\(handDifference) gasInputWork=\(piece.gasInputWork) centralStored=\(gasExpected) withMaterialDissipation=\(withDissipation) dE/df=\(booked) quotientRelativeErrors(d=1e-2,1e-3,1e-4)=\(errors) | ledger: residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) input(16)=\(fine.input) balanceWithoutInput(16)=\(fine.withoutInput) | movingReference: residual(8)=\(referenceCoarse.residual) residual(16)=\(referenceFine.residual) ratio=\(referenceRatio) extrapolated=\(referenceExtrapolated) input(16)=\(referenceFine.input) balanceWithoutInput(16)=\(referenceFine.balance) | kink \(kinkReport.joined(separator: " ")) | stiffGrab c=\(stiffCompliance): input=\(stiffInput) kinetic=\(stiffKinetic) dissipation=\(stiffDissipation) residual=\(stiffResidual) differenceRuleResidual=\(stiffResidual + differenceExcess)")
}

private func testW45GrabEventLedger() throws {
    // Discrete grab events and the zero-order hold in the input ledger. E_grab(x; g) = |x_v - u|^2/(2c).
    func grabEnergy(_ grab: GrabConstraint?, _ positions: [Vec2]) -> Double {
        grab.map { (positions[$0.vertex] - $0.target).lengthSquared / (2.0 * $0.compliance) } ?? 0.0
    }
    let disc = { try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-2, airDrag: 1e-2, tau: 0.04) }
    var body = try disc()
    let start = body.state.positions
    let g0 = GrabConstraint(vertex: 0, target: start[0] + Vec2(x: 1e-3, y: 0.0), compliance: 0.1)
    body.setGrab(g0)
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    for _ in 0..<3 { _ = world.step(dt: frameDt, substeps: 2, gravity: .zero) }
    // (i) A release and a regrab with a jumped target in one frame book the switched energy at x0, as they would in two
    // frames; the second piece has no event and an unchanged target.
    var x0 = world.bodies[0].kernel.state.positions
    let g1 = GrabConstraint(vertex: 0, target: g0.target + Vec2(x: 5e-3, y: 1e-3), compliance: 0.1)
    world.setGrab(nil, body: 0)
    world.setGrab(g1, body: 0)
    var step = world.step(dt: frameDt, substeps: 2, gravity: .zero)
    let regrab = grabEnergy(g1, x0) - grabEnergy(g0, x0)
    try expect(step.stopReason.isSuccess && abs(step.segments[0].handWork - regrab) <= 1e-12 * abs(regrab) && step.segments[1].handWork == 0.0,
               "release and regrab in one frame: \(step.segments.map(\.handWork)) vs switched energy \(regrab)")
    // (ii) A new grab and a target move in one frame (one piece): the switched energy of the new grab plus the move from it.
    x0 = world.bodies[0].kernel.state.positions
    world.setGrab(nil, body: 0)
    step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let release = -grabEnergy(g1, x0)
    try expect(step.stopReason.isSuccess && abs(step.segments[0].handWork - release) <= 1e-12 * abs(release), "release: \(step.segments[0].handWork) vs \(release)")
    x0 = world.bodies[0].kernel.state.positions
    let created = GrabConstraint(vertex: 5, target: x0[5] + Vec2(x: 0.0, y: 5e-4), compliance: 0.1)
    let createdMove = GrabConstraint(vertex: 5, target: created.target + Vec2(x: 1e-3, y: 0.0), compliance: 0.1)
    world.setGrab(created, body: 0)
    world.setGrab(createdMove, body: 0)
    step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    var x1 = world.bodies[0].kernel.state.positions
    let createdExpected = grabEnergy(created, x0) + Vec2.dot((createdMove.target - x1[5]) / 0.1, createdMove.target - created.target)
    try expect(step.stopReason.isSuccess && abs(step.segments[0].handWork - createdExpected) <= 1e-12 * abs(createdExpected),
               "new grab and move: \(step.segments[0].handWork) vs \(createdExpected)")
    // (iii) A compliance change of the same grab is an event: switched energy only.
    x0 = x1
    let stiffer = GrabConstraint(vertex: 5, target: createdMove.target, compliance: 0.05)
    world.setGrab(stiffer, body: 0)
    step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let complianceExpected = grabEnergy(stiffer, x0) - grabEnergy(createdMove, x0)
    try expect(step.stopReason.isSuccess && abs(step.segments[0].handWork - complianceExpected) <= 1e-12 * abs(complianceExpected),
               "compliance change: \(step.segments[0].handWork) vs \(complianceExpected)")
    // (iv) Ledger closure under refinement over a sequence of events (new grab with an offset, target move, vertex change,
    // compliance change, release, release and regrab in one frame).
    func eventRun(substeps: Int) throws -> (residual: Double, input: Double, scale: Double, balance: Double) {
        var events = try World(bodies: [try disc()], configuration: WorldConfiguration(boundaryDrag: .decision270))
        return try ledgerRun(&events, frames: 16, substeps: substeps) { world, frame in
            let positions = world.bodies[0].kernel.state.positions
            switch frame {
            case 2: world.setGrab(GrabConstraint(vertex: 0, target: positions[0] + Vec2(x: 1e-3, y: 0.0), compliance: 0.1), body: 0)
            case 4: world.setGrab(GrabConstraint(vertex: 0, target: positions[0] + Vec2(x: 1.5e-3, y: 5e-4), compliance: 0.1), body: 0)
            case 6: world.setGrab(GrabConstraint(vertex: 4, target: positions[4] + Vec2(x: 0.0, y: 1e-3), compliance: 0.1), body: 0)
            case 9: world.setGrab(GrabConstraint(vertex: 4, target: world.bodies[0].kernel.grab!.target, compliance: 0.05), body: 0)
            case 12: world.setGrab(nil, body: 0)
            case 14:
                world.setGrab(GrabConstraint(vertex: 8, target: positions[8], compliance: 0.1), body: 0)
                world.setGrab(nil, body: 0)
                world.setGrab(GrabConstraint(vertex: 8, target: positions[8] + Vec2(x: -1e-3, y: 0.0), compliance: 0.1), body: 0)
            default: break
            }
        }
    }
    let coarse = try eventRun(substeps: 8)
    let fine = try eventRun(substeps: 16)
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * fine.scale,
               "grab events: the residual must be first order: ratio \(ratio) extrapolated \(extrapolated) residual \(fine.residual) of |input| \(fine.scale)")
    try expect(abs(fine.balance) >= 10.0 * abs(fine.residual), "grab events: without the input work the balance must not close: \(fine.balance)")
    // (v) Zero-order hold: the target jumps at the frame start and the first piece books the whole jump by the end-point
    // rule ((u1 - x1_v)/c).(u1 - u0); later pieces of the frame book nothing; the residual is numerical dissipation.
    var heldBody = try disc()
    heldBody.setGrab(GrabConstraint(vertex: 0, target: start[0], compliance: 0.1))
    var held = try World(bodies: [heldBody], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: true))
    let jump = GrabConstraint(vertex: 0, target: start[0] + Vec2(x: 1e-3, y: 0.0), compliance: 0.1)
    held.setGrab(jump, body: 0)
    step = held.step(dt: frameDt, substeps: 1, gravity: .zero)
    x1 = held.bodies[0].kernel.state.positions
    let jumpExpected = Vec2.dot((jump.target - x1[0]) / 0.1, jump.target - start[0])
    try expect(step.stopReason.isSuccess && abs(step.segments[0].handWork - jumpExpected) <= 1e-12 * abs(jumpExpected), "hold jump: \(step.segments[0].handWork) vs \(jumpExpected)")
    let holdDrag = try ledgerRun(&held, frames: 12, substeps: 2) { world, frame in
        world.setGrab(GrabConstraint(vertex: 0, target: jump.target + Vec2(x: 5e-4 * Double(frame), y: 0.0), compliance: 0.1), body: 0)
    }
    try expect(holdDrag.input > 0.0 && holdDrag.residual <= 0.0 && abs(holdDrag.residual) <= 0.5 * holdDrag.input,
               "hold drag: positive input and a dissipative residual: input \(holdDrag.input) residual \(holdDrag.residual)")
    held.setGrab(GrabConstraint(vertex: 0, target: jump.target + Vec2(x: 7e-3, y: 0.0), compliance: 0.1), body: 0)
    step = held.step(dt: frameDt, substeps: 2, gravity: .zero)
    try expect(step.stopReason.isSuccess && step.segments[0].handWork > 0.0 && step.segments[1].handWork == 0.0, "hold: only the first piece books the jump: \(step.segments.map(\.handWork))")
    print("W45 releaseRegrab: booked=\(regrab) | release=\(release) newGrabAndMove=\(createdExpected) complianceChange=\(complianceExpected) | events: residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) |input|(16)=\(fine.scale) balanceWithoutInput(16)=\(fine.balance) | hold: jump=\(jumpExpected) dragInput=\(holdDrag.input) dragResidual=\(holdDrag.residual)")
}

private func testW44DampingRateGuard() throws {
    // Design 0.1 and R-P3-0a: a uniform velocity decay in the inertial target is an input error of the World.
    let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-3)
    let damped = try Kernel(state: body.state, reference: body.reference, parameters: KernelParameters())
    let shifted = try fanKernel(boundary: circle(center: Vec2(x: 0.02, y: 0.0), radius: 0.005, count: 16), center: Vec2(x: 0.02, y: 0.0), mu: 60.0, mass: 1e-3)
    let dampedShifted = try Kernel(state: shifted.state, reference: shifted.reference, parameters: KernelParameters(dampingRate: 1.5))
    var errors: [WorldInputError] = []
    let small = try Kernel(state: body.state, reference: body.reference, parameters: KernelParameters(dampingRate: 1e-12))
    for bodies in [[damped], [body, dampedShifted], [small]] {
        do {
            _ = try World(bodies: bodies, configuration: WorldConfiguration(boundaryDrag: .decision270))
        } catch let error as WorldInputError {
            errors.append(error)
        }
    }
    try expect(damped.parameters.dampingRate == PrototypeDefaults.dampingRate && errors == [.nonzeroDampingRate(body: 0), .nonzeroDampingRate(body: 1), .nonzeroDampingRate(body: 0)],
               "a World with dampingRate != 0 must be an input error: \(errors)")
    _ = try World(bodies: [body, shifted], configuration: WorldConfiguration(boundaryDrag: .decision270))
    print("W44 default dampingRate=\(PrototypeDefaults.dampingRate) errors=\(errors) zeroAccepted=true")
}

// MARK: Perf-opt batch (orchestrator ruling 10): hashes and the shared scenario

/// FNV-1a over 64-bit words (deterministic, unlike Swift's seeded Hasher).
private struct FNV64 {
    var value: UInt64 = 0xcbf2_9ce4_8422_2325
    mutating func word(_ bits: UInt64) {
        var b = bits
        for _ in 0..<8 {
            value = (value ^ (b & 0xff)) &* 0x0000_0100_0000_01b3
            b >>= 8
        }
    }
    mutating func int(_ v: Int) { word(UInt64(bitPattern: Int64(v))) }
    mutating func double(_ v: Double) { word(v.bitPattern) }
    mutating func vec(_ v: Vec2) { double(v.x); double(v.y) }
    var hex: String { String(value, radix: 16) }
}

private func stateHash(_ world: World) -> String {
    var hash = FNV64()
    for body in world.bodies {
        for p in body.kernel.state.positions { hash.vec(p) }
        for v in body.kernel.state.velocities { hash.vec(v) }
    }
    return hash.hex
}

private func systemHash(_ system: GlobalEnergySystem, into hash: inout FNV64) {
    hash.double(system.energy)
    for g in system.gradient { hash.double(g) }
    for g in system.baseGradient { hash.double(g) }
    for d in system.baseDiagonal { hash.double(d) }
    for d in system.dragOffDiagonal { hash.double(d) }
    hash.int(system.rows.count)
    for row in system.rows {
        hash.int(row.patternIndex); hash.double(row.residual); hash.double(row.inverseCompliance)
        for entry in row.jacobian { hash.int(entry.dof); hash.double(entry.value) }
    }
    hash.int(system.lowRankRows.count)
    for row in system.lowRankRows {
        hash.double(row.firstDerivative); hash.double(row.secondDerivative)
        for entry in row.jacobian { hash.int(entry.dof); hash.double(entry.value) }
    }
}

private func patternArrays(_ pattern: GlobalSparsePattern) -> [[Int]] {
    [pattern.columnStarts, pattern.rowIndices.map { Int($0) }, pattern.diagonalSlots, pattern.dragCouplingSlots] + pattern.rowPairSlots
}

/// Symbolic analysis of the portable backend as plain arrays (ordering, elimination tree, factor pattern, supernodes).
private func portableSymbolic(_ pattern: GlobalSparsePattern) -> [[Int]] {
    guard let p = pattern.portableFactorization else { return [] }
    return [[p.dimension, p.inputEntryCount], p.permutation, p.inversePermutation, p.parent, p.factorColumnStarts, p.factorRowIndices, p.supernodeStart]
}

/// Scenario of the perf-opt gates: two fans (tau 0.04, drag, fill-dependent cavity) falling onto the ground while they
/// close on each other, a wall moving in from the right, a grab on fan 0 whose target moves every frame and that switches
/// to another vertex at frame 4, and a fill ramp on fan 1 from frame 2. Per frame: state lines and the non-diagnostic
/// fields of every piece; separately the diagnostic fields and the pattern cache counters.
private struct PerfScenarioRun {
    var world: World
    var state: [[String]] = []
    var hashes: [String] = []
    var solver: [[String]] = []
    var diagnostic: [[String]] = []
    var outer: [[WorldOuterDiagnostic]] = []
    var segments: [[WorldSegmentDiagnostic]] = []
    var cacheCounters: [(hits: Int, misses: Int)] = []
}

private func perfBits(_ v: Double) -> String { v.isNaN ? "nan" : String(v.bitPattern) }
private func perfVBits(_ v: Vec2) -> String { "\(perfBits(v.x)),\(perfBits(v.y))" }

/// The non-diagnostic fields of a committed piece and of its outer iterations as bit patterns.
private func solverLine(_ s: WorldSegmentDiagnostic) -> String {
    let bits = perfBits, vbits = perfVBits
    let outer = s.outer.map { "\($0.island):\($0.outerIteration):\(bits($0.energyBefore)):\(bits($0.acceptedStepScale)):\($0.crossRows),\($0.externalRows),\($0.groundRows),\($0.selfRows)" }
    return "\(s.stopReason) \(bits(s.time)) \(bits(s.h)) \(s.islands) m\(s.islandMerges) d\(s.splitDepth) r\(s.seedRounds) c\(s.seedConstraints) p\(s.polylineLegs) t\(bits(s.inputTime)) f\(s.fills.map(bits)) g\(s.grabTargets.map { $0.map(vbits) ?? "-" }) a\(s.pairAdmissions.count) q\(s.deferredPairs) \(outer)"
}

private func perfScenario(_ base: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270), frames: Int = 10) throws -> PerfScenarioRun {
    let radius = 0.005
    let ca = Vec2(x: -radius - 0.3 * hContact, y: radius + 0.4 * hContact)
    let cb = Vec2(x: radius + 0.3 * hContact, y: radius + 0.4 * hContact + 1e-4)
    var a = try fanKernel(boundary: circle(center: ca, radius: radius, count: 16), center: ca, mu: 60.0, mass: 1e-4,
                          velocities: Array(repeating: Vec2(x: 0.2, y: -0.05), count: 17), airDrag: 1e-2, tau: 0.04, fillScale: (0.6, 1.4))
    let b = try fanKernel(boundary: circle(center: cb, radius: radius, count: 16), center: cb, mu: 60.0, mass: 1e-4,
                          velocities: Array(repeating: Vec2(x: -0.2, y: 0.0), count: 17), airDrag: 1e-2, tau: 0.04, fillScale: (0.6, 1.4))
    a.setGrab(GrabConstraint(vertex: 8, target: a.state.positions[8] + Vec2(x: -0.0005, y: 0.0), compliance: 0.05))
    let face = cb.x + radius + 0.5 * hContact
    var configuration = base
    configuration.ground = Ground(y: 0.0)
    configuration.obstacles = [movingRectangle(x0: face, x1: face + 0.01, y0: 0.0005, y1: 0.02, velocity: Vec2(x: -0.05, y: 0.0))]
    var run = PerfScenarioRun(world: try World(bodies: [a, b], configuration: configuration))
    let bits = perfBits, vbits = perfVBits
    for frame in 0..<frames {
        if let grab = run.world.bodies[0].kernel.grab {
            let vertex = frame == 4 ? 7 : grab.vertex
            let target = frame == 4 ? run.world.bodies[0].kernel.state.positions[7] : grab.target + Vec2(x: -0.0002, y: 0.0001)
            run.world.setGrab(GrabConstraint(vertex: vertex, target: target, compliance: grab.compliance), body: 0)
        }
        if frame >= 2 { run.world.setFill(0.5 + 0.01 * Double(frame - 1), body: 1) }
        let result = run.world.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81))
        run.state.append(stateSnapshot(run.world) + ["\(run.world.inputTime.bitPattern) \(result.stopReason) splits=\(result.splits)"])
        run.hashes.append(stateHash(run.world))
        run.solver.append(result.segments.map(solverLine))
        run.diagnostic.append(result.segments.map { s in
            let outer = s.outer.map { "\(bits($0.energyAfter)):\(bits($0.linearResidualNorm)):\(bits($0.relativeLinearResidual))" }
            return "\(bits(s.externalWork)) \(bits(s.pathExternalWork)) \(bits(s.dragDissipation)) \(bits(s.materialDissipation)) \(bits(s.resampleEnergy)) \(bits(s.gasInputWork)) \(bits(s.handWork)) rows\(s.crossRows),\(s.externalRows),\(s.groundRows),\(s.selfRows) gaps\(s.minimumCrossGap.map(bits) ?? "-"),\(s.minimumExternalGap.map(bits) ?? "-"),\(s.minimumGroundGap.map(bits) ?? "-") mom\(vbits(s.linearMomentum)),\(bits(s.angularMomentum)) gf\(s.grabForces.map { $0.map(vbits) ?? "-" }) ar\(s.areaResiduals.map(bits)) \(outer)"
        })
        run.outer.append(result.segments.flatMap(\.outer))
        run.segments.append(result.segments)
        #if !GOLDEN_BASE
        run.cacheCounters.append((run.world.patternCache.hits, run.world.patternCache.misses))
        #endif
        try expect(result.stopReason.isSuccess, "perf scenario frame \(frame) must advance: \(result.stopReason) \(String(describing: result.failure?.reason))")
    }
    return run
}

// MARK: W50 bitwise against the base commit (1098087) and the Newton outer cap (d17857b)

/// Hashes of the assembly, K0 pattern, both sparse solves, the edge CCD and the perf scenario trajectory. The constants were
/// printed by this function compiled against the sources of main 1098087 (before the batch) with -D GOLDEN_BASE, except
/// the four scenario hashes: the scenario commits pieces that used up the old truncating budget 8, so the Newton outer cap
/// (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 5.2) re-anchors them to the implementation d17857b
/// (World default cap 64, printed by this gate there); the gate still checks the scenario bitwise.
private func goldenHashes() throws -> [(String, String)] {
    let asset = try loadAsset("round")
    var kernel = try assetKernel(asset, airDrag: 1e-2, tau: 0.04)
    kernel.setGrab(GrabConstraint(vertex: 3, target: kernel.state.positions[3] + Vec2(x: 0.001, y: -0.0005), compliance: 0.05))
    var random = LCG(state: 20260924)
    let start = kernel.state.positions
    let positions = start.map { $0 + Vec2(x: (random.next() - 0.5) * 4e-4, y: (random.next() - 0.5) * 4e-4) }
    let target = start.map { $0 + Vec2(x: (random.next() - 0.5) * 2e-4, y: (random.next() - 0.5) * 2e-4) }
    var dofByParticle = Array(repeating: -1, count: start.count)
    var dofCount = 0
    for particle in dofByParticle.indices where particle % 11 != 5 {
        dofByParticle[particle] = dofCount
        dofCount += 2
    }
    var results: [(String, String)] = []
    var assembly = FNV64()
    var systems: [GlobalEnergySystem] = []
    for shape in [GlobalMaterialShapeEnergy.compressionResistant, .scaleInvariantShear] {
        for area in [GlobalMaterialAreaCoupling.sharedCavity, .localCells] {
            for contact in [GlobalMaterialSelfContact.boundaryIntegratedBarrier, .disabled] {
                let system = kernel.makeGlobalEnergySystem(
                    positions: positions, inertialTarget: target, substepStart: start, h: 1.0 / 240.0,
                    dofByParticle: dofByParticle, dofCount: dofCount, areaCoupling: area, selfContact: contact,
                    selfContactKappas: nil, shapeEnergy: shape
                )
                systemHash(system, into: &assembly)
                if contact == .boundaryIntegratedBarrier { systems.append(system) }
            }
        }
    }
    results.append(("assembly", assembly.hex))
    var patterns = FNV64()
    for backend in [SparseBackend.accelerate, .portable] {
        for (index, area) in [GlobalMaterialAreaCoupling.sharedCavity, .localCells].enumerated() {
            let rowDOFs = kernel.makeGlobalRowDOFs(dofByParticle: dofByParticle, areaCoupling: area, shapeEnergy: .compressionResistant)
            var pattern = Kernel.makeGlobalSparsePattern(rowDOFs: rowDOFs, dofCount: dofCount, includeDragCoupling: true, backend: backend)!
            defer { if let symbolic = pattern.symbolicFactorization { SparseCleanup(symbolic) } }
            if backend == .accelerate { for array in patternArrays(pattern) { for v in array { patterns.int(v) } } }
            var solve = FNV64()
            let linear = Kernel.solveSparsePositiveDefinite(system: systems[index], pattern: &pattern)!
            for v in linear.solution { solve.double(v) }
            solve.double(linear.residualNorm)
            results.append(("solve-\(backend.rawValue)-\(area.rawValue)", solve.hex))
        }
    }
    results.append(("pattern", patterns.hex))
    let (_, layout, pair) = try twoRoundWorld(asset)
    var ccd = FNV64()
    var motion = LCG(state: 42)
    for trial in 0..<4 {
        let displacements = pair.indices.map { index -> Vec2 in
            let side = index < asset.materialNormal.count ? 1.0 : -1.0
            return Vec2(x: side * 1e-3 * Double(trial + 1) + (motion.next() - 0.5) * 1e-4, y: (motion.next() - 0.5) * 1e-4)
        }
        let fraction = BoundaryCCD.earliestContactFraction(positions: pair, displacements: displacements, edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
        ccd.double(fraction ?? -1.0)
        if let event = BoundaryCCD.earliestContactEvent(positions: pair, displacements: displacements, edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true) {
            ccd.double(event.fraction); ccd.int(event.point); ccd.int(event.edge0); ccd.int(event.edge1)
        }
    }
    results.append(("ccd", ccd.hex))
    let run = try perfScenario()
    var trajectory = FNV64()
    for (frame, lines) in run.state.enumerated() {
        for line in lines + run.solver[frame] + run.diagnostic[frame] { for byte in line.utf8 { trajectory.int(Int(byte)) } }
    }
    results.append(("scenario-\(SparseBackend.selected.rawValue)", trajectory.hex))
    results.append(("scenario-final-state-\(SparseBackend.selected.rawValue)", run.hashes.last!))
    return results
}

private let goldenBase: [String: String] = [
    "assembly": "2b3e4bcd84041d59",
    "solve-accelerate-sharedCavity": "5464c19a74d04900", "solve-accelerate-localCells": "345e20fd666d49c7",
    "solve-portable-sharedCavity": "31c97bc9f4c6726b", "solve-portable-localCells": "b4b6e4565d4bcdee",
    "pattern": "7b3175425b6b1ddc", "ccd": "d027237809090675",
    // Re-anchored to d17857b (was 1098087: ef2783ea58772ce, 13f3db7a2d3f7b59, 8cf65deef4f85e4, b2a092ad0eaa80dd).
    "scenario-accelerate": "bd5dd938dc201e5f", "scenario-final-state-accelerate": "d82580b272675955",
    "scenario-portable": "84d5c51196a9ced3", "scenario-final-state-portable": "506ee84ce7ed85be",
]

private func testW50BitwiseAgainstBase() throws {
    let hashes = try goldenHashes()
    print("W50 " + hashes.map { "\($0.0)=\($0.1)" }.joined(separator: " "))
    for (name, value) in hashes where !name.hasPrefix("scenario-") || name.hasSuffix(SparseBackend.selected.rawValue) {
        guard let expected = goldenBase[name] else { throw TestFailure.assertion("no base hash for \(name)") }
        try expect(value == expected, "\(name) must equal its anchor commit bitwise: \(value) vs \(expected)")
    }
}

#if !GOLDEN_BASE

// MARK: W46 pattern builder and pattern cache

/// The K0 pattern construction of main 1098087 (Set and Dictionary of keys), verbatim apart from returning the arrays.
private func legacyPatternArrays(rowDOFs: [[Int]], dofCount: Int, includeDragCoupling: Bool) -> [[Int]] {
    if dofCount == 0 { return [[0], [], [], []] }
    var keys: Set<SparseSymmetricKey> = []
    keys.reserveCapacity(dofCount * 8)
    for dof in 0..<dofCount { keys.insert(SparseSymmetricKey(dof, dof)) }
    if includeDragCoupling {
        for base in stride(from: 0, to: dofCount, by: 2) {
            keys.insert(SparseSymmetricKey(base, base + 1))
        }
    }
    for dofs in rowDOFs {
        for first in dofs.indices {
            for second in 0...first { keys.insert(SparseSymmetricKey(dofs[first], dofs[second])) }
        }
    }
    let orderedKeys = keys.sorted {
        $0.column == $1.column ? $0.row < $1.row : $0.column < $1.column
    }
    let slotByKey = Dictionary(uniqueKeysWithValues: orderedKeys.enumerated().map { ($0.element, $0.offset) })
    var columnStarts = Array(repeating: 0, count: dofCount + 1)
    var rowIndices: [Int32] = []
    rowIndices.reserveCapacity(orderedKeys.count)
    var entryIndex = 0
    for column in 0..<dofCount {
        columnStarts[column] = entryIndex
        while entryIndex < orderedKeys.count && orderedKeys[entryIndex].column == column {
            rowIndices.append(Int32(orderedKeys[entryIndex].row))
            entryIndex += 1
        }
    }
    columnStarts[dofCount] = entryIndex
    let diagonalSlots = (0..<dofCount).map { slotByKey[SparseSymmetricKey($0, $0)]! }
    let dragCouplingSlots = includeDragCoupling
        ? stride(from: 0, to: dofCount, by: 2).map { slotByKey[SparseSymmetricKey($0, $0 + 1)]! }
        : []
    let rowPairSlots = rowDOFs.map { dofs in
        var slots: [Int] = []
        slots.reserveCapacity(dofs.count * (dofs.count + 1) / 2)
        for first in dofs.indices {
            for second in 0...first { slots.append(slotByKey[SparseSymmetricKey(dofs[first], dofs[second])]!) }
        }
        return slots
    }
    return [columnStarts, rowIndices.map { Int($0) }, diagonalSlots, dragCouplingSlots] + rowPairSlots
}

private func testW46PatternBuilderAndCache() throws {
    // (i) The hash-free builder equals the Set/Dictionary construction on real island layouts and random row lists.
    let asset = try loadAsset("round")
    var cases: [(name: String, rows: [[Int]], dofs: Int, drag: Bool)] = []
    var grabbed = try assetKernel(asset, airDrag: 1e-2, tau: 0.04, fixed: [0, 17, 40])
    grabbed.setGrab(GrabConstraint(vertex: 5, target: grabbed.state.positions[5], compliance: 0.05))
    let (_, pairLayout, _) = try twoRoundWorld(asset)
    cases.append(("round-pair", pairLayout.rowDOFs, pairLayout.dofCount, pairLayout.includeDragCoupling))
    let grabWorld = try World(bodies: [grabbed], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let grabLayout = grabWorld.makeLayout(bodyIndices: [0])
    cases.append(("round-grab-drag-fixed", grabLayout.rowDOFs, grabLayout.dofCount, grabLayout.includeDragCoupling))
    let notch = try notchKernel(areaCoupling: true)
    var notchMap = Array(repeating: -1, count: notch.state.positions.count)
    var notchDOFs = 0
    for particle in notchMap.indices where notch.state.inverseMasses[particle] > 0.0 { notchMap[particle] = notchDOFs; notchDOFs += 2 }
    cases.append(("notch-local-cells", notch.makeGlobalRowDOFs(dofByParticle: notchMap, areaCoupling: .localCells, shapeEnergy: .scaleInvariantShear), notchDOFs, false))
    var random = LCG(state: 46)
    for trial in 0..<24 {
        let dofs = 2 * (1 + Int(random.next() * 40))
        var rows: [[Int]] = []
        for _ in 0..<Int(random.next() * 60) {
            if !rows.isEmpty && random.next() < 0.3 { rows.append(rows.last!); continue }
            let width = Int(random.next() * 7)
            rows.append((0..<width).map { _ in Int(random.next() * Double(dofs)) })
        }
        cases.append(("random-\(trial)", rows, dofs, random.next() < 0.5))
    }
    cases.append(("empty", [], 0, false))
    for entry in cases {
        let built = Kernel.makeGlobalSparsePattern(rowDOFs: entry.rows, dofCount: entry.dofs, includeDragCoupling: entry.drag, backend: .portable)!
        let legacy = legacyPatternArrays(rowDOFs: entry.rows, dofCount: entry.dofs, includeDragCoupling: entry.drag)
        try expect(patternArrays(built) == legacy, "\(entry.name): the builder must equal the Set/Dictionary construction")
    }

    // (ii) Hits return the arrays and symbolic analysis of a rebuild, and solves with a cached pattern are bitwise those of
    // a fresh one, in any order of use (history independence), for both backends.
    let system = try goldenSystem(grabbed, layout: grabLayout)
    for backend in [SparseBackend.accelerate, .portable] {
        let cache = WorldPatternCache(capacity: 4)
        func fresh() -> GlobalSparsePattern {
            Kernel.makeGlobalSparsePattern(rowDOFs: grabLayout.rowDOFs, dofCount: grabLayout.dofCount, includeDragCoupling: grabLayout.includeDragCoupling, backend: backend)!
        }
        var reference = fresh()
        defer { WorldPatternCache.release(reference) }
        let expected = Kernel.solveSparsePositiveDefinite(system: system, pattern: &reference)!
        var solutions: [[UInt64]] = []
        for round in 0..<3 {
            var cached = cache.pattern(rowDOFs: grabLayout.rowDOFs, dofCount: grabLayout.dofCount, includeDragCoupling: grabLayout.includeDragCoupling, backend: backend)!.pattern
            try expect(patternArrays(cached) == patternArrays(reference) && portableSymbolic(cached) == portableSymbolic(reference), "\(backend) round \(round): cached pattern must equal a rebuild")
            let linear = Kernel.solveSparsePositiveDefinite(system: system, pattern: &cached)!
            solutions.append(linear.solution.map(\.bitPattern) + [linear.residualNorm.bitPattern])
            // A different key in between must not change the next hit.
            _ = cache.pattern(rowDOFs: pairLayout.rowDOFs, dofCount: pairLayout.dofCount, includeDragCoupling: pairLayout.includeDragCoupling, backend: backend)
        }
        try expect(solutions.allSatisfy { $0 == expected.solution.map(\.bitPattern) + [expected.residualNorm.bitPattern] }, "\(backend): solves with the cached pattern must equal the fresh solve bitwise")
        try expect(cache.hits == 4 && cache.misses == 2, "\(backend): 2 misses then hits: \(cache.hits)/\(cache.misses)")
    }

    // (iii) Keys that differ in one component only get their own patterns in any order of use: the same shape (DOF
    // count, drag, row count and row widths) with one grab row on another vertex (the invalidation a grab switch needs),
    // the same rows without drag coupling, and the same key on the other backend.
    var otherGrab = grabbed
    otherGrab.setGrab(GrabConstraint(vertex: 6, target: grabbed.state.positions[6], compliance: 0.05))
    let otherLayout = try World(bodies: [otherGrab], configuration: WorldConfiguration(boundaryDrag: .decision270)).makeLayout(bodyIndices: [0])
    var dragless = try assetKernel(asset, airDrag: 0.0, tau: 0.04, fixed: [0, 17, 40])
    dragless.setGrab(grabbed.grab)
    let draglessLayout = try World(bodies: [dragless], configuration: WorldConfiguration(boundaryDrag: .decision270)).makeLayout(bodyIndices: [0])
    try expect(otherLayout.rowDOFs.count == grabLayout.rowDOFs.count && otherLayout.rowDOFs.map(\.count) == grabLayout.rowDOFs.map(\.count)
               && otherLayout.rowDOFs != grabLayout.rowDOFs && otherLayout.dofCount == grabLayout.dofCount
               && draglessLayout.rowDOFs == grabLayout.rowDOFs && draglessLayout.includeDragCoupling != grabLayout.includeDragCoupling,
               "fixtures: same shape with a different grab row; same rows without drag")
    let layouts = [grabLayout, otherLayout, pairLayout, draglessLayout]
    let shared = WorldPatternCache(capacity: 8)
    let sequence: [(Int, SparseBackend)] = [(0, .portable), (1, .portable), (0, .portable), (3, .portable), (2, .portable), (1, .portable),
                                            (0, .accelerate), (3, .portable), (0, .portable), (0, .accelerate)]
    for (k, backend) in sequence {
        let layout = layouts[k]
        let hit = shared.pattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling, backend: backend)!.pattern
        let rebuilt = Kernel.makeGlobalSparsePattern(rowDOFs: layout.rowDOFs, dofCount: layout.dofCount, includeDragCoupling: layout.includeDragCoupling, backend: backend)!
        defer { WorldPatternCache.release(rebuilt) }
        try expect(patternArrays(hit) == patternArrays(rebuilt) && portableSymbolic(hit) == portableSymbolic(rebuilt)
                   && (hit.symbolicFactorization == nil) == (rebuilt.symbolicFactorization == nil),
                   "key \(k) \(backend) must get its own pattern")
    }
    try expect(shared.hits == 5 && shared.misses == 5, "distinct-key counters: \(shared.hits)/\(shared.misses)")

    // (iv) Eviction of the least recently used entry, then a rebuild on the next use.
    let keys = layouts.map(\.rowDOFs)
    let dofCounts = layouts.map(\.dofCount)
    let drags = layouts.map(\.includeDragCoupling)
    let small = WorldPatternCache(capacity: 2)
    for k in [0, 1, 2, 0] {
        let hit = small.pattern(rowDOFs: keys[k], dofCount: dofCounts[k], includeDragCoupling: drags[k], backend: .accelerate)!.pattern
        try expect(patternArrays(hit) == legacyPatternArrays(rowDOFs: keys[k], dofCount: dofCounts[k], includeDragCoupling: drags[k]), "eviction: key \(k)")
    }
    try expect(small.count == 2 && small.evictions == 2 && small.misses == 4 && small.hits == 0, "eviction counters: \(small.evictions) \(small.misses) \(small.hits)")
    let unkept = WorldPatternCache(capacity: 0)
    let lookup = unkept.pattern(rowDOFs: keys[0], dofCount: dofCounts[0], includeDragCoupling: drags[0], backend: .accelerate)!
    try expect(lookup.callerReleases && unkept.count == 0, "capacity 0 keeps nothing")
    WorldPatternCache.release(lookup.pattern)
    print("W46 builderCases=\(cases.count) (largest dofs=\(cases.map(\.dofs).max()!)) cachedEqualsRebuild=true bothBackendsBitwise=true distinctKeyCounters=\(shared.hits)/\(shared.misses) evictions=\(small.evictions)")
}

/// Island system of a one-body layout at a perturbed state (for the solve comparisons of W46).
private func goldenSystem(_ kernel: Kernel, layout: IslandLayout) throws -> GlobalEnergySystem {
    var random = LCG(state: 7)
    let start = kernel.state.positions
    let positions = start.map { $0 + Vec2(x: (random.next() - 0.5) * 2e-4, y: (random.next() - 0.5) * 2e-4) }
    return kernel.makeGlobalEnergySystem(
        positions: positions, inertialTarget: start, substepStart: start, h: 1.0 / 240.0,
        dofByParticle: layout.bodyDOFMaps[0], dofCount: layout.dofCount, areaCoupling: .sharedCavity,
        selfContact: .boundaryIntegratedBarrier, selfContactKappas: nil, shapeEnergy: .compressionResistant
    )
}

// MARK: W47 pattern cache and assembly reuse in the World

private func testW47CacheAndReuseInWorld() throws {
    let reference = try perfScenario()
    var noCache = WorldConfiguration(boundaryDrag: .decision270)
    noCache.patternCacheCapacity = 0
    var noReuse = WorldConfiguration(boundaryDrag: .decision270)
    noReuse.reuseAcceptedAssembly = false
    var neither = noCache
    neither.reuseAcceptedAssembly = false
    var tiny = WorldConfiguration(boundaryDrag: .decision270)
    tiny.patternCacheCapacity = 1
    for (name, configuration) in [("capacity0", noCache), ("noReuse", noReuse), ("neither", neither), ("capacity1", tiny)] {
        let run = try perfScenario(configuration)
        try expect(run.state == reference.state, "\(name): committed states must equal the default bitwise")
        try expect(run.solver == reference.solver && run.diagnostic == reference.diagnostic, "\(name): every piece and outer diagnostic must equal the default bitwise")
    }
    // The Newton system after an accepted step is that of the accepted trial: its energy is the energyAfter just reported.
    var chained = 0
    for outer in reference.outer {
        for (previous, next) in zip(outer, outer.dropFirst()) where next.island == previous.island && next.outerIteration == previous.outerIteration + 1 {
            try expect(next.energyBefore.bitPattern == previous.energyAfter.bitPattern, "outer \(next.outerIteration) must start at the accepted trial energy: \(next.energyBefore) vs \(previous.energyAfter)")
            chained += 1
        }
    }
    let counters = reference.cacheCounters
    let grabFrameMisses = counters[4].misses - counters[3].misses
    try expect(chained > 0 && counters.last!.hits > counters.last!.misses && grabFrameMisses > 0,
               "reuse chain \(chained), cache hits \(counters.last!.hits) misses \(counters.last!.misses), grab-switch misses \(grabFrameMisses)")
    // The cache belongs to its World (not a process-global singleton): the counters are exactly this World's own lookups
    // (the earlier gates ran many other lookups in this process), a freshly built World starts empty with its own
    // instance, and only value copies share the instance.
    try expect(counters.last!.hits == 18 && counters.last!.misses == 2, "the scenario's own lookups must be 18 hits and 2 misses: \(counters.last!.hits)/\(counters.last!.misses)")
    let first = try World(bodies: reference.world.bodies.map(\.kernel), configuration: WorldConfiguration(boundaryDrag: .decision270))
    let second = try World(bodies: reference.world.bodies.map(\.kernel), configuration: WorldConfiguration(boundaryDrag: .decision270))
    let copy = first
    try expect(first.patternCache !== second.patternCache && first.patternCache !== reference.world.patternCache && copy.patternCache === first.patternCache,
               "every World must own its cache instance (value copies share it)")
    try expect(second.patternCache.hits == 0 && second.patternCache.misses == 0 && second.patternCache.evictions == 0, "a new World must start with an empty cache")
    print("W47 frames=\(reference.state.count) pieces=\(reference.segments.map(\.count).reduce(0, +)) outers=\(reference.outer.map(\.count).reduce(0, +)) chained=\(chained) cacheHits=\(counters.last!.hits) misses=\(counters.last!.misses) missesAtGrabSwitch=\(grabFrameMisses) ownInstance=true equalTo=[capacity0,noReuse,neither,capacity1] finalStateHash=\(reference.hashes.last!)")
}

// MARK: W48 sort-and-sweep CCD broad phase

/// Global length scale of `BoundaryCCD.broadPhasePairs`, recomputed with the same expressions in the same order.
private func broadPhaseGlobalScale(positions: [Vec2], displacements: [Vec2], edges: [(i0: Int, i1: Int)]) -> Double {
    var scale = sqrt(Double.leastNormalMagnitude)
    var lower = Vec2(x: Double.infinity, y: Double.infinity)
    var upper = Vec2(x: -Double.infinity, y: -Double.infinity)
    for edge in edges {
        let a0 = positions[edge.i0], a1 = positions[edge.i1]
        let da0 = displacements[edge.i0], da1 = displacements[edge.i1]
        let a0End = a0 + da0, a1End = a1 + da1
        scale = max(scale, (a1 - a0).length)
        scale = max(scale, (a1End - a0End).length)
        scale = max(scale, da0.length)
        scale = max(scale, da1.length)
        lower = Vec2(x: min(lower.x, min(min(a0.x, a1.x), min(a0End.x, a1End.x))), y: min(lower.y, min(min(a0.y, a1.y), min(a0End.y, a1End.y))))
        upper = Vec2(x: max(upper.x, max(max(a0.x, a1.x), max(a0End.x, a1End.x))), y: max(upper.y, max(max(a0.y, a1.y), max(a0End.y, a1End.y))))
    }
    return max(scale, (upper - lower).length)
}

/// Earliest contact fraction of the all-pairs loop the broad phase replaced (edges with distinct owners and no shared node).
private func allPairsContactFraction(positions: [Vec2], displacements: [Vec2], edges: [(i0: Int, i1: Int)]) -> Double? {
    var earliest: Double?
    for i in edges.indices {
        for j in edges.indices where j > i {
            let e = edges[i], f = edges[j]
            let scale = BoundaryCCD.pairLengthScale(positions[e.i0], positions[e.i1], displacements[e.i0], displacements[e.i1],
                                                    positions[f.i0], positions[f.i1], displacements[f.i0], displacements[f.i1])
            if !BoundaryCCD.sweptBoundsOverlap(positions[e.i0], positions[e.i1], displacements[e.i0], displacements[e.i1],
                                               positions[f.i0], positions[f.i1], displacements[f.i0], displacements[f.i1],
                                               tolerance: BoundaryCCD.scaledCoordinateTolerance(scale)) { continue }
            if let value = BoundaryCCD.firstContactFraction(
                firstStart0: positions[e.i0], firstStart1: positions[e.i1], firstDisplacement0: displacements[e.i0], firstDisplacement1: displacements[e.i1],
                secondStart0: positions[f.i0], secondStart1: positions[f.i1], secondDisplacement0: displacements[f.i0], secondDisplacement1: displacements[f.i1]
            ) {
                if earliest == nil || value < earliest! { earliest = value }
            }
        }
    }
    return earliest
}

private func testW48CCDBroadPhaseMargin() throws {
    // (i) Pairs at gaps around their own tolerance, the worst case of the margin argument: two collinear edges A (i0 at the
    // near end of the sweep) and B (i0 at the far end), so the distance of the two i0 nodes spans the whole box, plus two
    // short filler edges inside that box (offset 1e-9 L sideways, which leaves the rounded diagonal unchanged). The global
    // scale then equals the pair scale bitwise (checked), so the margin factor alone decides. Even trials put A at a random
    // origin with gaps of 0 to 2.5 times 256 eps 2L; odd trials put A's end exactly at coordinate 0 and B's start at the
    // fixed point g = tolerance(g), where any margin factor below 1 (even 1 - 2^-52) drops the pair.
    let eps256 = 256.0 * Double.ulpOfOne
    var random = LCG(state: 48)
    var constructed = 0
    var toleranceOnly = 0
    var droppedAtHalf = 0
    var droppedAt099 = 0
    var tightPairs = 0
    var fractionsCompared = 0
    for trial in 0..<400 {
        let length = 1e-3 * (1.0 + 99.0 * random.next())
        let tight = trial % 2 == 1
        let vertical = (trial / 2) % 2 == 1
        let moving = (trial / 4) % 2 == 1
        let axis = vertical ? Vec2(x: 0.0, y: 1.0) : Vec2(x: 1.0, y: 0.0)
        let side = Vec2(x: axis.y, y: axis.x) * (1e-9 * length)
        // Edge A moves away from B along the axis by up to half its length; B is beyond A's swept box.
        let d = moving ? -length * 0.5 * random.next() : 0.0
        func layout(origin: Vec2, gap: Double, at gapStart: Vec2?) -> (positions: [Vec2], displacements: [Vec2]) {
            let aEnd = gapStart ?? origin + axis * length
            let bStart = gapStart.map { $0 + axis * gap } ?? origin + axis * (length + gap)
            let bFar = gapStart.map { $0 + axis * (gap + length) } ?? origin + axis * (2.0 * length + gap)
            let positions = [origin, aEnd, bFar, bStart,
                             origin + axis * (0.25 * length) + side, origin + axis * (0.5 * length) + side,
                             bStart + axis * (0.25 * length) + side, bStart + axis * (0.5 * length) + side]
            var displacements = Array(repeating: Vec2.zero, count: positions.count)
            displacements[0] = axis * d
            displacements[1] = axis * d
            return (positions, displacements)
        }
        let edges: [(i0: Int, i1: Int)] = [(0, 1), (2, 3), (4, 5), (6, 7)]
        func pairTolerance(_ p: [Vec2], _ v: [Vec2]) -> Double {
            BoundaryCCD.scaledCoordinateTolerance(BoundaryCCD.pairLengthScale(p[0], p[1], v[0], v[1], p[2], p[3], v[2], v[3]))
        }
        var positions: [Vec2]
        var displacements: [Vec2]
        var gap: Double
        if tight {
            // A = [-L, 0] along the axis (its end exactly 0), B from g to g + L: A's box ends at 0 and B's starts at g,
            // so the broad-phase test with margin m passes exactly when m >= g.
            let origin = axis * (-length)
            gap = eps256 * 2.0 * length
            (positions, displacements) = layout(origin: origin, gap: gap, at: .zero)
            for _ in 0..<16 {
                let t = pairTolerance(positions, displacements)
                if t == gap { break }
                gap = t
                (positions, displacements) = layout(origin: origin, gap: gap, at: .zero)
            }
            while pairTolerance(positions, displacements) < gap {
                gap = pairTolerance(positions, displacements)
                (positions, displacements) = layout(origin: origin, gap: gap, at: .zero)
            }
        } else {
            let origin = Vec2(x: (random.next() - 0.5) * length, y: (random.next() - 0.5) * length)
            let factor = [0.0, 0.3, 0.55, 0.8, 0.95, 0.97, 0.985, 0.995, 1.0, 1.001, 1.05, 1.5, 2.5][(trial / 8) % 13]
            gap = factor * eps256 * 2.0 * length
            (positions, displacements) = layout(origin: origin, gap: gap, at: nil)
        }
        let global = broadPhaseGlobalScale(positions: positions, displacements: displacements, edges: edges)
        let pairScale = BoundaryCCD.pairLengthScale(positions[0], positions[1], displacements[0], displacements[1], positions[2], positions[3], displacements[2], displacements[3])
        try expect(global == pairScale, "trial \(trial): the fixture's global scale \(global) must equal the pair scale \(pairScale)")
        let unit = BoundaryCCD.scaledCoordinateTolerance(global)
        let pairs = BoundaryCCD.broadPhasePairs(positions: positions, displacements: displacements, edges: edges)
        let pairSet = Set(pairs.map { $0.0 * 16 + $0.1 })
        try expect(pairs.map { $0.0 * 16 + $0.1 } == pairSet.sorted(), "broad-phase pairs must be unique and in ascending order")
        for i in edges.indices {
            for j in edges.indices where j > i {
                let e = edges[i], f = edges[j]
                let scale = BoundaryCCD.pairLengthScale(positions[e.i0], positions[e.i1], displacements[e.i0], displacements[e.i1],
                                                        positions[f.i0], positions[f.i1], displacements[f.i0], displacements[f.i1])
                let tolerance = BoundaryCCD.scaledCoordinateTolerance(scale)
                // The broad phase's own test on the same boxes with margin t is sweptBoundsOverlap with tolerance t.
                func overlap(_ t: Double) -> Bool {
                    BoundaryCCD.sweptBoundsOverlap(positions[e.i0], positions[e.i1], displacements[e.i0], displacements[e.i1],
                                                   positions[f.i0], positions[f.i1], displacements[f.i0], displacements[f.i1], tolerance: t)
                }
                guard overlap(tolerance) else { continue }
                try expect(pairSet.contains(i * 16 + j), "trial \(trial): pair (\(i), \(j)) passes sweptBoundsOverlap but is missing from the broad phase")
                if i == 0 && j == 1 {
                    constructed += 1
                    if !overlap(0.0) { toleranceOnly += 1 }
                    if !overlap(0.5 * unit) { droppedAtHalf += 1 }
                    if !overlap(0.99 * unit) { droppedAt099 += 1 }
                    if tight {
                        try expect(tolerance == unit && !overlap((1.0 - Double.ulpOfOne) * unit), "trial \(trial): the tight pair must need the full margin: gap \(gap), unit \(unit)")
                        tightPairs += 1
                    }
                }
            }
        }
        // End to end: the exact CCD over the broad phase equals the all-pairs loop.
        let fraction = BoundaryCCD.earliestContactFraction(positions: positions, displacements: displacements, edges: edges, owners: [0, 1, 2, 3], includeSameOwner: false)
        let allPairs = allPairsContactFraction(positions: positions, displacements: displacements, edges: edges)
        try expect(fraction?.bitPattern == allPairs?.bitPattern, "trial \(trial): broad-phase CCD \(String(describing: fraction)) must equal the all-pairs loop \(String(describing: allPairs))")
        if allPairs != nil { fractionsCompared += 1 }
    }
    try expect(toleranceOnly > 0 && droppedAtHalf > 0 && droppedAt099 > 0 && tightPairs == 200 && fractionsCompared > 0,
               "the fixture must contain pairs admitted only by the tolerance (\(toleranceOnly)), pairs margin factors 0.5 (\(droppedAtHalf)) and 0.99 (\(droppedAt099)) would drop, 200 tight pairs (\(tightPairs)) and detected contacts (\(fractionsCompared))")

    // (ii) Ties keep the first pair in edge-list order: two exact (dyadic) copies of a point hitting a segment at fraction
    // 1/2, the copy with the lower edge indices placed at larger x so that the sweep meets it second.
    let tiePositions = [Vec2(x: 8.0, y: 1.0), Vec2(x: 8.0, y: 2.0), Vec2(x: 7.5, y: 0.0), Vec2(x: 8.5, y: 0.0),
                        Vec2(x: 0.0, y: 1.0), Vec2(x: 0.0, y: 2.0), Vec2(x: -0.5, y: 0.0), Vec2(x: 0.5, y: 0.0)]
    let tieDisplacements = [Vec2(x: 0.0, y: -2.0), Vec2(x: 0.0, y: -2.0), .zero, .zero, Vec2(x: 0.0, y: -2.0), Vec2(x: 0.0, y: -2.0), .zero, .zero]
    let tieEdges: [(i0: Int, i1: Int)] = [(0, 1), (2, 3), (4, 5), (6, 7)]
    let event = BoundaryCCD.earliestContactEvent(positions: tiePositions, displacements: tieDisplacements, edges: tieEdges, owners: [0, 1, 0, 1], includeSameOwner: false)
    try expect(event?.fraction == 0.5 && event?.point == 0 && event?.edge0 == 2 && event?.edge1 == 3, "tie: the first pair in edge order must win: \(String(describing: event))")

    // (iii) Non-finite input returns every pair, so the exact code sees what the all-pairs loop saw: 20 random edges with
    // disjoint nodes, one coordinate of a position or displacement set to NaN, +inf or -inf (or a finite displacement
    // whose end position overflows).
    var nonFiniteTrials = 0
    var nonFiniteContacts = 0
    for trial in 0..<2000 {
        let m = 20
        var positions: [Vec2] = []
        var displacements: [Vec2] = []
        for _ in 0..<m {
            let p = Vec2(x: random.next(), y: random.next())
            let q = p + Vec2(x: (random.next() - 0.5) * 0.2, y: (random.next() - 0.5) * 0.2)
            positions += [p, q]
            displacements += [Vec2(x: (random.next() - 0.5) * 0.1, y: (random.next() - 0.5) * 0.1), Vec2(x: (random.next() - 0.5) * 0.1, y: (random.next() - 0.5) * 0.1)]
        }
        let node = Int(random.next() * Double(2 * m)) % (2 * m)
        let bad = [Double.nan, .infinity, -.infinity][trial % 3]
        switch (trial / 3) % 5 {
        case 0: positions[node].x = bad
        case 1: positions[node].y = bad
        case 2: displacements[node].x = bad
        case 3: displacements[node].y = bad
        default: positions[node].x = Double.greatestFiniteMagnitude; displacements[node].x = Double.greatestFiniteMagnitude
        }
        let edges = (0..<m).map { (i0: 2 * $0, i1: 2 * $0 + 1) }
        let pairs = BoundaryCCD.broadPhasePairs(positions: positions, displacements: displacements, edges: edges)
        try expect(pairs.count == m * (m - 1) / 2, "non-finite trial \(trial): the broad phase must return every pair, got \(pairs.count)")
        let fraction = BoundaryCCD.earliestContactFraction(positions: positions, displacements: displacements, edges: edges, owners: Array(0..<m), includeSameOwner: false)
        let allPairs = allPairsContactFraction(positions: positions, displacements: displacements, edges: edges)
        try expect(fraction?.bitPattern == allPairs?.bitPattern, "non-finite trial \(trial): \(String(describing: fraction)) must equal the all-pairs loop \(String(describing: allPairs))")
        nonFiniteTrials += 1
        if allPairs != nil { nonFiniteContacts += 1 }
    }
    print("W48 trials=400 constructedPairs=\(constructed) toleranceOnly=\(toleranceOnly) droppedAtHalfMargin=\(droppedAtHalf) droppedAtMargin0.99=\(droppedAt099) tightPairs=\(tightPairs) contactsCompared=\(fractionsCompared) margin=\(BoundaryCCD.broadPhaseMarginFactor)x tieEvent=\(String(describing: event)) nonFiniteTrials=\(nonFiniteTrials) allPairsReturned=\(nonFiniteTrials) nonFiniteContacts=\(nonFiniteContacts)")
}

// MARK: W49 diagnostics off

/// Every diagnostics configuration other than `.all`: all off, and each single switch off.
private let diagnosticsOffVariants: [(String, WorldDiagnostics)] = [
    ("none", .none),
    ("ledgerOff", WorldDiagnostics(ledger: false, convergedEnergy: true, linearResidual: true, segmentState: true)),
    ("convergedEnergyOff", WorldDiagnostics(ledger: true, convergedEnergy: false, linearResidual: true, segmentState: true)),
    ("residualOff", WorldDiagnostics(ledger: true, convergedEnergy: true, linearResidual: false, segmentState: true)),
    ("segmentStateOff", WorldDiagnostics(ledger: true, convergedEnergy: true, linearResidual: true, segmentState: false)),
]

private func testW49DiagnosticsOff() throws {
    let on = try perfScenario()
    let partial = diagnosticsOffVariants
    var off: PerfScenarioRun?
    for (name, diagnostics) in partial {
        var configuration = WorldConfiguration(boundaryDrag: .decision270)
        configuration.diagnostics = diagnostics
        let run = try perfScenario(configuration)
        try expect(run.hashes == on.hashes, "\(name): stateHash must equal diagnostics on in every frame")
        try expect(run.state == on.state && run.solver == on.solver, "\(name): committed state and solver fields must equal diagnostics on")
        if name == "none" { off = run }
    }
    let none = off!
    // Outer diagnostics: off differs only in energyAfter of the converged (last) outer iteration of an island and in the
    // residuals, which are NaN there; everything else is bitwise the same.
    var converged = 0
    for (frame, (onOuter, offOuter)) in zip(on.outer, none.outer).enumerated() {
        try expect(onOuter.count == offOuter.count, "frame \(frame): same outer iterations")
        for (index, (a, b)) in zip(onOuter, offOuter).enumerated() {
            let last = index + 1 == onOuter.count || onOuter[index + 1].island != a.island || onOuter[index + 1].outerIteration != a.outerIteration + 1
            try expect(a.island == b.island && a.outerIteration == b.outerIteration && a.energyBefore.bitPattern == b.energyBefore.bitPattern
                       && a.acceptedStepScale.bitPattern == b.acceptedStepScale.bitPattern && a.crossRows == b.crossRows && a.selfRows == b.selfRows
                       && a.groundRows == b.groundRows && a.externalRows == b.externalRows, "frame \(frame) outer \(index): solver fields must be equal")
            try expect(a.energyAfter.bitPattern == b.energyAfter.bitPattern || (b.energyAfter.isNaN && last && a.acceptedStepScale == 1.0 && a.energyAfter.isFinite),
                       "frame \(frame) outer \(index): energyAfter differs only at a converged last outer")
            try expect(b.linearResidualNorm.isNaN == a.linearResidualNorm.isFinite && b.relativeLinearResidual.isNaN == a.relativeLinearResidual.isFinite
                       || a.linearResidualNorm.bitPattern == b.linearResidualNorm.bitPattern && a.relativeLinearResidual == 0.0,
                       "frame \(frame) outer \(index): residuals are NaN wherever a solve ran")
            if b.energyAfter.isNaN { converged += 1 }
        }
    }
    try expect(converged > 0, "the scenario must contain converged outer iterations")
    let pieces = none.segments.flatMap { $0 }
    try expect(pieces.allSatisfy { $0.externalWork.isNaN && $0.pathExternalWork.isNaN && $0.dragDissipation.isNaN && $0.materialDissipation.isNaN
                                    && $0.gasInputWork.isNaN && $0.handWork.isNaN && $0.resampleEnergy.isNaN && $0.ledgerCPUSeconds == 0.0
                                    && $0.crossRows == 0 && $0.groundRows == 0 && $0.minimumGroundGap == nil && $0.linearMomentum.x.isNaN
                                    && $0.grabForces.isEmpty && $0.areaResiduals.isEmpty }, "off: every diagnostic field takes its off value")
    let onPieces = on.segments.flatMap { $0 }
    try expect(onPieces.contains { $0.externalWork != 0.0 } && onPieces.contains { $0.handWork != 0.0 } && onPieces.contains { $0.gasInputWork != 0.0 }
               && onPieces.contains { $0.groundRows > 0 } && onPieces.contains { $0.crossRows > 0 }, "the scenario must exercise the ledger, the ground and cross contact")
    print("W49 frames=\(on.hashes.count) configurations=\(partial.map(\.0)) stateHashEqual=true finalStateHash=\(on.hashes.last!) convergedOuters=\(converged) pieces=\(pieces.count)")
}

// MARK: W51 diagnostics off on the rejection, split, polyline, window and merge paths

/// Everything a step decides and commits, as bit patterns: the state, the stop reason, the splits and their causes, the
/// failure record's reason, depth and h, the pair events and every piece's non-diagnostic fields.
private func stepTrace(_ world: World, _ result: WorldStepResult) -> [String] {
    let failure = result.failure.map { "\($0.reason) d\($0.splitDepth) h\(perfBits($0.h)) e\($0.failingEvent.map { "\($0.point),\($0.edge0),\($0.edge1)" } ?? "-")" } ?? "-"
    return stateSnapshot(world) + [stateHash(world), "\(result.stopReason) splits=\(result.splits) causes=\(result.splitCauses) failure=\(failure) input=\(perfBits(world.inputTime)) pairEvents=\(world.pairEvents.map { "\($0.body),\($0.external),\($0.admitted),\(String(describing: $0.block)),\($0.energy.map(perfBits) ?? "-")" })"]
        + result.segments.map(solverLine)
}

private struct DiagnosticsFixtureRun {
    var trace: [String] = []
    var features: [String: Int] = [:]
}

private func testW51DiagnosticsOffOnAllPaths() throws {
    let radius = 0.005
    func configured(_ base: WorldConfiguration, _ diagnostics: WorldDiagnostics) -> WorldConfiguration {
        var configuration = base
        configuration.diagnostics = diagnostics
        return configuration
    }
    func record(_ run: inout DiagnosticsFixtureRun, _ world: World, _ result: WorldStepResult) {
        run.trace += stepTrace(world, result)
        run.features["splits", default: 0] += result.splits
        run.features["merges", default: 0] += result.segments.reduce(0) { $0 + $1.islandMerges }
        run.features["polylinePieces", default: 0] += result.segments.filter { $0.polylineLegs > 0 }.count
        run.features["admissions", default: 0] += result.segments.reduce(0) { $0 + $1.pairAdmissions.count }
        run.features["deferredPieces", default: 0] += result.segments.filter { $0.deferredPairs > 0 }.count
        run.features["rejected", default: 0] += result.stopReason.isSuccess ? 0 : 1
        run.features["pathRejections", default: 0] += result.splitCauses.filter { $0 == .acceptPathContact }.count + (result.stopReason == .acceptPathContact ? 1 : 0)
    }
    // Each fixture is a gate's World scenario, rebuilt and stepped under the given diagnostics.
    let fixtures: [(String, [String], (WorldDiagnostics) throws -> DiagnosticsFixtureRun)] = [
        ("W12 island merge", ["merges"], { d in
            func square(x0: Double) -> [Vec2] {
                let corners = [Vec2(x: x0, y: 0.0), Vec2(x: x0 + 0.01, y: 0.0), Vec2(x: x0 + 0.01, y: 0.01), Vec2(x: x0, y: 0.01)]
                var points: [Vec2] = []
                for side in 0..<4 {
                    let next: Vec2 = corners[(side + 1) % 4]
                    points.append(corners[side])
                    points.append((corners[side] + next) * 0.5)
                }
                return points
            }
            var a = try fanKernel(boundary: square(x0: 0.0), center: Vec2(x: 0.005, y: 0.005), mu: 60.0, mass: 1e-4)
            let b = try fanKernel(boundary: square(x0: 0.012), center: Vec2(x: 0.017, y: 0.005), mu: 60.0, mass: 1e-4)
            a.setGrab(GrabConstraint(vertex: 3, target: Vec2(x: 0.016, y: 0.005), compliance: 1e-3))
            var world = try World(bodies: [a, b], configuration: configured(WorldConfiguration(boundaryDrag: .decision270), d))
            var run = DiagnosticsFixtureRun()
            record(&run, world, world.step(dt: 1.0 / 240.0, substeps: 1, gravity: .zero))
            return run
        }),
        ("W13 infeasible committed start and seeded wall contact", ["rejected"], { d in
            let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
            let gap = 0.5 * hContact
            let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 0.2, y: 0.0))
            var run = DiagnosticsFixtureRun()
            var naive = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], newtonStart: .committedStart, maxSplitDepth: 0), d))
            record(&run, naive, naive.step(dt: hSegment, substeps: 1, gravity: .zero))
            var seeded = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], maxSplitDepth: 0), d))
            record(&run, seeded, seeded.step(dt: hSegment, substeps: 1, gravity: .zero))
            return run
        }),
        ("W16 seed infeasible after three halvings", ["rejected", "splits"], { d in
            let rail0 = (0...4).map { Vec2(x: Double($0) * 0.01 / 4.0, y: 0.0) }
            let strip = try stripKernel(rail0: rail0, rail1: rail0.map { $0 + Vec2(x: 0.0, y: 1e-3) })
            let gap = 0.5 * hContact
            let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: 1.5))
            let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: 1e-3 + gap, y1: 1e-3 + gap + 0.01, velocity: Vec2(x: 0.0, y: -1.5))
            var world = try World(bodies: [strip], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [lower, upper], inputHoldMode: true), d))
            world.setFill(0.7, body: 0)
            var run = DiagnosticsFixtureRun()
            record(&run, world, world.step(dt: hSegment, substeps: 1, gravity: .zero))
            return run
        }),
        ("W22 seed triangle split", ["splits"], { d in
            let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
            let gap = 0.5 * hContact
            let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0), stop: hSegment)
            var world = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]), d))
            var run = DiagnosticsFixtureRun()
            record(&run, world, world.step(dt: hSegment, substeps: 1, gravity: .zero))
            return run
        }),
        ("W23 two-body splits, polyline-certified unsplit piece and post-Newton rejection", ["splits", "pathRejections", "polylinePieces", "rejected"], { d in
            var run = DiagnosticsFixtureRun()
            var fast = try twoFanWorld(relativeSpeed: 4.0, configuration: configured(WorldConfiguration(boundaryDrag: .decision270), d))
            record(&run, fast, fast.step(dt: hSegment, substeps: 1, gravity: .zero))
            var strict = try World(bodies: fast.bodies.map(\.kernel), configuration: configured(WorldConfiguration(boundaryDrag: .decision270, maxSplitDepth: 0), d))
            record(&run, strict, strict.step(dt: hSegment, substeps: 1, gravity: .zero))
            record(&run, fast, fast.step(dt: hSegment, substeps: 1, gravity: .zero))
            let rail0 = (0...4).map { Vec2(x: 0.0, y: Double($0) * 0.005) }
            let strip = try stripKernel(rail0: rail0, rail1: rail0.map { $0 + Vec2(x: 1e-3, y: 0.0) })
            let plate = movingRectangle(x0: -1.5e-3, x1: -0.5e-3, y0: -0.01, y1: 0.03, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0))
            var naive = try World(bodies: [strip], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate], newtonStart: .committedStart, maxSplitDepth: 0), d))
            record(&run, naive, naive.step(dt: hSegment, substeps: 1, gravity: Vec2(x: 0.0, y: -9.81)))
            return run
        }),
        ("W35 deferred window admission", ["admissions", "deferredPieces"], { d in
            let center = Vec2(x: 0.0, y: radius + 2.0 * hContact)
            let body = try fanKernel(boundary: circle(center: center, radius: radius, count: 16), center: center, mu: 60.0, mass: 1e-4, tau: 0.04)
            let start = WindowRectangle(left: -0.06, right: circle(center: center, radius: radius, count: 16)[3].x + 0.005 + 0.5 * hContact, bottom: -0.01, top: 0.03)
            func shifted(_ dx: Double) -> WindowRectangle { WindowRectangle(left: start.left + dx, right: start.right + dx, bottom: start.bottom, top: start.top) }
            let window = KinematicWindow(radius: 0.0, keyframes: [
                WindowKeyframe(time: 0.0, rectangle: start), WindowKeyframe(time: 20.0 * hSegment, rectangle: shifted(-0.025)),
                WindowKeyframe(time: 34.0 * hSegment, rectangle: shifted(-0.025)), WindowKeyframe(time: 74.0 * hSegment, rectangle: shifted(0.025)),
            ])
            var world = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)), d))
            _ = try world.insertWindow(window)
            var run = DiagnosticsFixtureRun()
            for _ in 0..<12 { record(&run, world, world.step(gravity: Vec2(x: 0.0, y: -9.80665))) }
            return run
        }),
        ("W37 slide past a corner certified by the polyline", ["polylinePieces"], { d in
            let square = KinematicPolyline(vertices: [Vec2(x: -0.02, y: -0.02), Vec2(x: 0.0, y: -0.02), Vec2(x: 0.0, y: 0.0), Vec2(x: -0.02, y: 0.0)])
            let r = 0.003
            let start = Vec2(x: -0.003, y: 0.5 * hContact + r)
            let diamond = [Vec2(x: 0.0, y: -r), Vec2(x: r, y: 0.0), Vec2(x: 0.0, y: r), Vec2(x: -r, y: 0.0)].map { start + $0 }
            let sliding = try fanKernel(boundary: diamond, center: start, mu: 60.0, mass: 1e-4, velocities: Array(repeating: Vec2(x: 0.5, y: 0.0), count: 5))
            var slide = try World(bodies: [sliding], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [square], maxSplitDepth: 0), d))
            var run = DiagnosticsFixtureRun()
            for _ in 0..<16 { record(&run, slide, slide.step(gravity: Vec2(x: 0.0, y: -2.0 * 9.80665))) }
            return run
        }),
        ("W21 and W37 acceptance checks called directly", [], { d in
            // End state inside a box, path through a plate, inverted path, clean control (W21) and the corner polyline
            // cases (W37 a to e), each through the World's acceptance with these diagnostics.
            let body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
            let x0 = body.state.positions
            func translated(_ v: Vec2) -> [Vec2] { x0.map { $0 + v } }
            func reason(_ violation: (reason: WorldStopReason, event: WorldSeedConstraint?)?) -> String {
                violation.map { "\($0.reason) \($0.event.map { "\($0.point),\($0.edge0),\($0.edge1),\(perfBits($0.eventFraction))" } ?? "-")" } ?? "nil"
            }
            let box = KinematicPolyline(vertices: [Vec2(x: 0.02, y: -0.02), Vec2(x: 0.06, y: -0.02), Vec2(x: 0.06, y: 0.02), Vec2(x: 0.02, y: 0.02)])
            let boxed = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [box]), d))
            let plate = KinematicPolyline(vertices: [Vec2(x: 0.008, y: -0.02), Vec2(x: 0.009, y: -0.02), Vec2(x: 0.009, y: 0.02), Vec2(x: 0.008, y: 0.02)])
            let plated = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [plate]), d))
            let free = try World(bodies: [body], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, selfContact: .disabled), d))
            var run = DiagnosticsFixtureRun()
            run.trace.append(reason(boxed.acceptanceViolation(x0: [x0], x: [translated(Vec2(x: 0.04, y: 0.0))], from: boxed.committedExternal, to: boxed.committedExternal)))
            run.trace.append("\(String(describing: boxed.endStateViolation([translated(Vec2(x: 0.04, y: 0.0))])))")
            run.trace.append(reason(plated.acceptanceViolation(x0: [x0], x: [translated(Vec2(x: 0.02, y: 0.0))], from: plated.committedExternal, to: plated.committedExternal)))
            run.trace.append(reason(free.acceptanceViolation(x0: [x0], x: [x0.map { Vec2(x: -$0.x, y: -4.0 * $0.y) }], from: [], to: [])))
            run.trace.append(reason(plated.acceptanceViolation(x0: [x0], x: [translated(Vec2(x: 0.001, y: 0.0))], from: plated.committedExternal, to: plated.committedExternal)))
            let square = KinematicPolyline(vertices: [Vec2(x: -0.02, y: -0.02), Vec2(x: 0.0, y: -0.02), Vec2(x: 0.0, y: 0.0), Vec2(x: -0.02, y: 0.0)])
            let r = 0.003
            let center = Vec2(x: -0.001, y: 0.5 * hContact + r)
            let diamond = try fanKernel(boundary: [Vec2(x: 0.0, y: -r), Vec2(x: r, y: 0.0), Vec2(x: 0.0, y: r), Vec2(x: -r, y: 0.0)].map { center + $0 }, center: center, mu: 60.0, mass: 1e-4)
            let world = try World(bodies: [diamond], configuration: configured(WorldConfiguration(boundaryDrag: .decision270, obstacles: [square]), d))
            let frames = world.committedExternal
            let y0 = diamond.state.positions
            func moved(_ v: Vec2) -> [Vec2] { y0.map { $0 + v } }
            let x = moved(Vec2(x: 0.002, y: -1.5 * hContact))
            let over = moved(Vec2(x: 0.002, y: 0.0))
            var folded = over
            folded[4] = over[0] + Vec2(x: 0.0, y: -0.5 * hContact)
            for via in [[], [[over]], [[moved(Vec2(x: 0.0, y: -1.5 * hContact))]], [[over], [folded]], [[moved(Vec2(x: -0.002, y: 0.0))]], [[y0]], [[y0], [over]]] as [[[[Vec2]]]] {
                let accepted = world.acceptance(x0: [y0], x: [x], from: frames, to: frames, via: via)
                run.trace.append("\(reason(accepted.violation)) legs=\(accepted.polylineLegs) chord=\(reason(accepted.chord))")
            }
            return run
        }),
    ]
    var summary: [String] = []
    for (name, required, fixture) in fixtures {
        let on = try fixture(.all)
        for feature in required {
            try expect((on.features[feature] ?? 0) > 0, "\(name): the fixture must exercise \(feature): \(on.features)")
        }
        for (variant, diagnostics) in diagnosticsOffVariants {
            let off = try fixture(diagnostics)
            try expect(off.trace.count == on.trace.count, "\(name) \(variant): the trace must have the same length")
            for (index, (a, b)) in zip(on.trace, off.trace).enumerated() {
                try expect(a == b, "\(name) \(variant): line \(index) must equal diagnostics on bitwise: \(a.prefix(200)) vs \(b.prefix(200))")
            }
        }
        summary.append("\(name.split(separator: " ").first!)[\(required.map { "\($0)=\(on.features[$0]!)" }.joined(separator: ","))|lines=\(on.trace.count)]")
    }
    print("W51 variants=\(diagnosticsOffVariants.map(\.0)) fixtures=\(summary.joined(separator: " ")) equal=true")
}

// MARK: Phase 3 P3-A friction gates W52-W61

/// Q13 defaults: balloon slider 80 (mu = 1), window slider 60 (mu = 0.375).
private let defaultBalloonFriction = FrictionCoefficient.mu(slider: 80.0)
private let defaultWindowFriction = FrictionCoefficient.mu(slider: 60.0)

private func withFriction(_ base: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270), balloon: Double = defaultBalloonFriction, window: Double = defaultWindowFriction) -> WorldConfiguration {
    var configuration = base
    configuration.balloonFriction = balloon
    configuration.windowFriction = window
    return configuration
}

private func emptySystem(_ dofCount: Int) -> GlobalEnergySystem {
    GlobalEnergySystem(
        energy: 0.0, gradient: Array(repeating: 0.0, count: dofCount), baseGradient: Array(repeating: 0.0, count: dofCount),
        rows: [], baseDiagonal: Array(repeating: 0.0, count: dofCount), dragOffDiagonal: [], lowRankRows: []
    )
}

/// Square fan body of side `side` with its bottom-left corner at `corner`, `perSide` boundary edges per side.
private func squareKernel(corner: Vec2, side: Double, perSide: Int, mu: Double, mass: Double, tau: Double = 0.0, velocity: Vec2 = .zero) throws -> Kernel {
    var boundary: [Vec2] = []
    let d = side / Double(perSide)
    for k in 0..<perSide { boundary.append(corner + Vec2(x: Double(k) * d, y: 0.0)) }
    for k in 0..<perSide { boundary.append(corner + Vec2(x: side, y: Double(k) * d)) }
    for k in 0..<perSide { boundary.append(corner + Vec2(x: side - Double(k) * d, y: side)) }
    for k in 0..<perSide { boundary.append(corner + Vec2(x: 0.0, y: side - Double(k) * d)) }
    let center = corner + Vec2(x: 0.5 * side, y: 0.5 * side)
    return try fanKernel(boundary: boundary, center: center, mu: mu, mass: mass, velocities: Array(repeating: velocity, count: boundary.count + 1), tau: tau)
}

/// Two square fans of different materials (mu 60 and 600) side by side, 0.5h apart, the right one raised by a third of an
/// edge so that vertices meet edges; with `ground` both rest 0.5h above the ground.
private func mixedSquarePair(_ configuration: WorldConfiguration, ground: Bool = false) throws -> World {
    let side = 0.01
    let a = try squareKernel(corner: Vec2(x: 0.0, y: 0.5 * hContact), side: side, perSide: 4, mu: 60.0, mass: 1e-4)
    let b = try squareKernel(corner: Vec2(x: side + 0.5 * hContact, y: 0.5 * hContact + (ground ? 0.0 : side / 12.0)), side: side, perSide: 4, mu: 600.0, mass: 1e-4)
    var configuration = configuration
    if ground { configuration.ground = Ground(y: 0.0) }
    return try World(bodies: [a, b], configuration: configuration)
}

/// Harmonic pair modulus written out here (not `World.pairShearModulus`).
private func harmonicModulus(_ a: Double, _ b: Double) -> Double { 2.0 / (1.0 / a + 1.0 / b) }

/// Independent slip of a world frame at island positions (world identity mapped through `layout`).
private func frameSlip(_ frame: WorldFrictionFrame, layout: IslandLayout, positions: [Vec2]) -> Double {
    var relative = Vec2.zero
    for k in frame.owners.indices {
        let owner = frame.owners[k]
        let particle = owner >= 0 ? layout.particleOffsets[layout.bodyIndices.firstIndex(of: owner)!] + frame.indices[k]
            : layout.obstacleNodeOffsets[-1 - owner] + frame.indices[k]
        relative += (positions[particle] - frame.startPositions[k]) * frame.coefficients[k]
    }
    return Vec2.dot(frame.tangent, relative)
}

private func frictionEnergyAndGradient(_ rows: [FrictionRow], positions: [Vec2], layout: IslandLayout) -> GlobalEnergySystem {
    var system = emptySystem(layout.dofCount)
    _ = World.addFriction(rows, positions: positions, layout: layout, to: &system)
    return system
}

private func testW52FrictionFrameDerivatives() throws {
    let asset = try loadAsset("round")
    let h = hSegment
    let epsilon = FrictionCoefficient.defaultCreepSpeed * h
    var summary: [String] = []
    struct Fixture {
        var name: String
        var world: World
        var x0: [[Vec2]]
        var frames0: [ExternalFrame]
        var frames1: [ExternalFrame]
    }
    var fixtures: [Fixture] = []
    // (a) Two flattened round patches in contact: many A -> B and B -> A frames, PE and PP.
    do {
        let patch = flattenedRoundPatch(asset)
        let legalA = try assetKernel(asset)
        let legalB = try assetKernel(asset, positions: asset.materialNormal.map { $0 + Vec2(x: 1.0, y: 0.0) })
        let world = try World(bodies: [legalA, legalB], configuration: withFriction())
        fixtures.append(Fixture(name: "cross", world: world, x0: [patch.a, patch.b], frames0: world.committedExternal, frames1: world.committedExternal))
    }
    // (d) Two squares of different materials (mu 60 and 600): the cross frames use the harmonic pair modulus.
    do {
        let world = try mixedSquarePair(withFriction())
        fixtures.append(Fixture(name: "mixed", world: world, x0: world.bodies.map(\.kernel.state.positions), frames0: world.committedExternal, frames1: world.committedExternal))
    }
    // (b) A square body resting 0.5h above the top edge of a window that moves 0.4 eps tangentially over the piece: body
    // vertices against window pieces and window nodes against the body's bottom edge.
    do {
        let rect = WindowRectangle(left: -0.1, right: 0.15, bottom: -0.05, top: 0.0)
        let moved = WindowRectangle(left: rect.left + 0.4 * epsilon, right: rect.right + 0.4 * epsilon, bottom: rect.bottom, top: rect.top)
        let window = KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.0, rectangle: rect), WindowKeyframe(time: h, rectangle: moved)])
        var configuration = withFriction()
        configuration.windows = [window]
        let body = try squareKernel(corner: Vec2(x: -0.0021, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 60.0, mass: 1e-4)
        let world = try World(bodies: [body], configuration: configuration)
        fixtures.append(Fixture(name: "window", world: world, x0: [body.state.positions], frames0: world.externalFrames(at: 0.0), frames1: world.externalFrames(at: h)))
    }
    // (c) The same square 0.5h above the ground.
    do {
        var configuration = withFriction()
        configuration.ground = Ground(y: 0.0)
        let body = try squareKernel(corner: Vec2(x: -0.0021, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 60.0, mass: 1e-4)
        let world = try World(bodies: [body], configuration: configuration)
        fixtures.append(Fixture(name: "ground", world: world, x0: [body.state.positions], frames0: world.committedExternal, frames1: world.committedExternal))
    }
    for fixture in fixtures {
        let world = fixture.world
        let frames = world.frictionFrames(x0: fixture.x0, external: fixture.frames0)
        try expect(!frames.isEmpty, "\(fixture.name): the fixture must have friction frames")
        for (a, b) in zip(frames, frames.dropFirst()) {
            try expect(a.key.lexicographicallyPrecedes(b.key), "\(fixture.name): frames must be in strictly ascending (owner, source, target) order: \(a.key) \(b.key)")
        }
        let layout0 = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: fixture.frames0)
        let positions0 = world.islandPositions(layout: layout0, bodyPositions: fixture.x0, external: fixture.frames0)
        let allDOF = Array(stride(from: 0, to: 2 * layout0.particleCount, by: 2))
        // Frozen quantities: unit normal and tangent, and lambda n = minus the net gradient of the direction's integral at q.
        var worstLambda = 0.0
        var kinds: [WorldFrictionFrame.Kind: Int] = [:]
        for frame in frames {
            kinds[frame.kind, default: 0] += 1
            try expect(abs(frame.normal.length - 1.0) <= 1e-12 && abs(frame.tangent.length - 1.0) <= 1e-12 && abs(Vec2.dot(frame.normal, frame.tangent)) <= 1e-12,
                       "\(fixture.name): n and t must be orthonormal")
            try expect(frame.mu == (frame.kind == .cross ? defaultBalloonFriction : defaultWindowFriction), "\(fixture.name): the pair coefficient must follow the contact kind")
            let owner = frame.owners[0]
            let q = owner >= 0 ? layout0.particleOffsets[owner] + frame.indices[0] : layout0.obstacleNodeOffsets[-1 - owner] + frame.indices[0]
            var gradient = Vec2.zero
            switch frame.kind {
            case .cross:
                let b = frame.key[2]
                let mu = harmonicModulus(world.bodies[owner].shearModulusMu2D, world.bodies[b].shearModulusMu2D)
                let c = World.sourceContact(positions: positions0, sources: layout0.bodySources[owner], weights: layout0.bodySourceWeights[owner], mu: mu,
                                            target: layout0.bodyTargets[b], dofByParticle: allDOF, dofCount: 2 * layout0.particleCount)!
                gradient = Vec2(x: c.gradient[2 * q], y: c.gradient[2 * q + 1])
            case .external:
                let body = owner >= 0 ? owner : frame.key[2]
                let k = owner >= 0 ? frame.key[2] - world.bodies.count : -1 - owner
                let sides = world.externalSides(layout: layout0, positions: positions0, body: body, obstacle: k, frame: fixture.frames0[k])!
                let mu = world.bodies[body].shearModulusMu2D
                let c = owner >= 0
                    ? World.sourceContact(positions: positions0, sources: sides.sources, weights: sides.weights, mu: mu, target: sides.externalTarget, dofByParticle: allDOF, dofCount: 2 * layout0.particleCount)!
                    : World.sourceContact(positions: positions0, sources: layout0.obstacleSources[k], weights: fixture.frames0[k].weights, mu: mu, target: sides.target, dofByParticle: allDOF, dofCount: 2 * layout0.particleCount)!
                gradient = Vec2(x: c.gradient[2 * q], y: c.gradient[2 * q + 1])
            case .ground:
                let c = world.groundContact(layout: layout0, positions: positions0, body: owner, ground: world.configuration.ground!)
                gradient = Vec2(x: 0.0, y: c.gradient[layout0.dofByParticle[q] + 1] ?? 0.0)
            }
            worstLambda = max(worstLambda, (frame.normal * frame.normalForce + gradient).length / frame.normalForce)
        }
        try expect(worstLambda <= 1e-9, "\(fixture.name): lambda n must equal minus the net direction gradient at the source: \(worstLambda)")
        // Body pairs: frames of both directions (A -> B and B -> A), and on every body the frames' lambda n add up to the net
        // cross-contact force: F_A = Sum_{A -> B} lambda n - Sum_{B -> A} lambda n = -grad_A (I(A -> B) + I(B -> A)).
        var worstCrossForce = 0.0
        if kinds[.cross, default: 0] > 0 {
            for a in world.bodies.indices {
                for b in world.bodies.indices where b != a {
                    try expect(frames.contains { $0.kind == .cross && $0.owners[0] == a && $0.key[2] == b },
                               "\(fixture.name): body pair \(a), \(b) must have frames of the direction \(a) -> \(b)")
                }
            }
            let mu = harmonicModulus(world.bodies[0].shearModulusMu2D, world.bodies[1].shearModulusMu2D)
            var contact = Array(repeating: 0.0, count: 2 * layout0.particleCount)
            for (a, b) in [(0, 1), (1, 0)] {
                let c = World.sourceContact(positions: positions0, sources: layout0.bodySources[a], weights: layout0.bodySourceWeights[a], mu: mu,
                                            target: layout0.bodyTargets[b], dofByParticle: allDOF, dofCount: 2 * layout0.particleCount)!
                for dof in contact.indices { contact[dof] += c.gradient[dof] }
            }
            for body in 0..<2 {
                var fromFrames = Vec2.zero
                for frame in frames where frame.kind == .cross {
                    fromFrames += frame.normal * (frame.normalForce * (frame.owners[0] == body ? 1.0 : -1.0))
                }
                var expected = Vec2.zero
                for i in 0..<world.bodies[body].kernel.state.positions.count {
                    let particle = layout0.particleOffsets[body] + i
                    expected -= Vec2(x: contact[2 * particle], y: contact[2 * particle + 1])
                }
                worstCrossForce = max(worstCrossForce, (fromFrames - expected).length / expected.length)
            }
            try expect(worstCrossForce <= 1e-9, "\(fixture.name): the frames' lambda n must add up to the net cross-contact force on each body: \(worstCrossForce)")
        }
        // Derivatives of D_fric in the island of the piece (external nodes at W1).
        let layout = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: fixture.frames1)
        let rows = world.islandFrictionRows(frames, layout: layout, h: h)
        try expect(rows.count == frames.count, "\(fixture.name): every frame must map into the all-body island")
        var random = LCG(state: 11)
        var worstGradient = 0.0
        var worstHessian = 0.0
        var worstBalance = 0.0
        var worstLedger = 0.0
        var stickCounts: [Int] = []
        let free = (0..<layout.particleCount).filter { layout.dofByParticle[$0] >= 0 }
        for amplitude in [0.3, 1.0, 3.0] {
            var x = fixture.x0
            for b in x.indices {
                for i in x[b].indices where world.bodies[b].kernel.state.inverseMasses[i] > 0.0 {
                    let angle = 2.0 * Double.pi * random.next()
                    x[b][i] += Vec2(x: cos(angle), y: sin(angle)) * (amplitude * epsilon)
                }
            }
            let positions = world.islandPositions(layout: layout, bodyPositions: x, external: fixture.frames1)
            let system = frictionEnergyAndGradient(rows, positions: positions, layout: layout)
            stickCounts.append(system.lowRankRows.count)
            try expect(system.lowRankRows.allSatisfy { $0.secondDerivative > 0.0 }, "\(fixture.name): every friction row has positive curvature")
            let scale = system.gradient.reduce(0.0) { max($0, abs($1)) }
            func energy(_ d: [Double], _ eta: Double) -> Double {
                var shifted = positions
                for particle in free {
                    let base = layout.dofByParticle[particle]
                    shifted[particle] += Vec2(x: d[base], y: d[base + 1]) * eta
                }
                return frictionEnergyAndGradient(rows, positions: shifted, layout: layout).energy
            }
            func gradientAt(_ d: [Double], _ eta: Double) -> [Double] {
                var shifted = positions
                for particle in free {
                    let base = layout.dofByParticle[particle]
                    shifted[particle] += Vec2(x: d[base], y: d[base + 1]) * eta
                }
                return frictionEnergyAndGradient(rows, positions: shifted, layout: layout).gradient
            }
            for _ in 0..<8 {
                var d = (0..<layout.dofCount).map { _ in random.next() - 0.5 }
                let dn = norm(d)
                d = d.map { $0 / dn }
                let eta = 1e-3 * epsilon
                let fd = (energy(d, eta) - energy(d, -eta)) / (2.0 * eta)
                let analytic = zip(system.gradient, d).reduce(0.0) { $0 + $1.0 * $1.1 }
                worstGradient = max(worstGradient, abs(fd - analytic) / max(scale, 1e-300))
                if amplitude != 1.0 {
                    let gp = gradientAt(d, eta), gm = gradientAt(d, -eta)
                    var hd = Array(repeating: 0.0, count: layout.dofCount)
                    for row in system.lowRankRows {
                        let jd = row.jacobian.reduce(0.0) { $0 + $1.value * d[$1.dof] }
                        for entry in row.jacobian { hd[entry.dof] += row.secondDerivative * jd * entry.value }
                    }
                    let hScale = rows.reduce(0.0) { max($0, $1.mu * $1.frame.normalForce * 2.0 / epsilon) }
                    for dof in 0..<layout.dofCount { worstHessian = max(worstHessian, abs((gp[dof] - gm[dof]) / (2.0 * eta) - hd[dof]) / hScale) }
                }
            }
            if kinds[.cross, default: 0] > 0 {
                var sum = Vec2.zero
                var total = 0.0
                for particle in free {
                    let base = layout.dofByParticle[particle]
                    sum += Vec2(x: system.gradient[base], y: system.gradient[base + 1])
                    total += abs(system.gradient[base]) + abs(system.gradient[base + 1])
                }
                worstBalance = max(worstBalance, sum.length / total)
            }
            // Ledger: mu lambda f1(|s|) |s| with f1 written out here.
            var expected = 0.0
            for frame in frames {
                let y = abs(frameSlip(frame, layout: layout, positions: positions))
                let r = y / epsilon
                expected += frame.mu * frame.normalForce * (r < 1.0 ? 2.0 * r - r * r : 1.0) * y
            }
            let booked = world.frictionDissipation(frames, x1: x, external: fixture.frames1, h: h)
            try expect(booked >= 0.0, "\(fixture.name): friction dissipation must be non-negative: \(booked)")
            worstLedger = max(worstLedger, abs(booked - expected) / max(expected, 1e-300))
        }
        // At x0 the slip is the prescribed target displacement only: -beta (W1 - W0) for body sources, t.(W1 - W0) for window
        // sources, 0 for body targets and the ground.
        let positionsAtStart = world.islandPositions(layout: layout, bodyPositions: fixture.x0, external: fixture.frames1)
        var worstStart = 0.0
        let shift = fixture.frames1.first.map { zip($0.nodes, fixture.frames0[0].nodes).map { $0 - $1 } }
        for frame in frames {
            var expected = 0.0
            for k in frame.owners.indices where frame.owners[k] < 0 { expected += frame.coefficients[k] * Vec2.dot(frame.tangent, shift![frame.indices[k]]) }
            worstStart = max(worstStart, abs(frameSlip(frame, layout: layout, positions: positionsAtStart) - expected) / epsilon)
        }
        try expect(worstStart <= 1e-9, "\(fixture.name): the slip at x0 must be the prescribed target displacement: \(worstStart) eps")
        try expect(worstGradient <= 1e-5, "\(fixture.name): friction gradient must match central differences: \(worstGradient)")
        try expect(worstHessian <= 1e-5, "\(fixture.name): friction rows must match gradient differences: \(worstHessian)")
        try expect(worstBalance <= 1e-12, "\(fixture.name): source and target friction forces must balance: \(worstBalance)")
        try expect(worstLedger <= 1e-12, "\(fixture.name): frictionDissipation must equal mu lambda f1(|s|)|s|: \(worstLedger)")
        try expect(stickCounts[0] > 0 && stickCounts[2] < frames.count, "\(fixture.name): the amplitudes must cover sticking and sliding frames: \(stickCounts) of \(frames.count)")
        summary.append("\(fixture.name)[frames=\(frames.count) kinds=\(kinds.map { "\($0.key):\($0.value)" }.sorted()) stick(0.3,1,3eps)=\(stickCounts) lambdaRel=\(worstLambda) crossForceRel=\(worstCrossForce) gradRel=\(worstGradient) hessRel=\(worstHessian) balance=\(worstBalance) ledgerRel=\(worstLedger) startSlip=\(worstStart)]")
    }
    print("W52 \(summary.joined(separator: " "))")
}

/// Two fans and a window, zero gravity and drag: fan A slides on the window top while fan B hits it obliquely. With
/// `drift` everything (both fans and the window) moves at +drift in addition.
private func galileanRun(drift: Double, frames: Int) throws -> (relative: [[[Vec2]]], dissipation: [Double], pieces: [WorldSegmentDiagnostic]) {
    let radius = 0.005
    let rect = WindowRectangle(left: -0.05, right: 0.05, bottom: -0.02, top: 0.0)
    let moved = WindowRectangle(left: rect.left + drift, right: rect.right + drift, bottom: rect.bottom, top: rect.top)
    let window = KinematicWindow(radius: 0.002, keyframes: drift == 0.0 ? [WindowKeyframe(time: 0.0, rectangle: rect)]
                                 : [WindowKeyframe(time: 0.0, rectangle: rect), WindowKeyframe(time: 1.0, rectangle: moved)])
    let ca = Vec2(x: 0.0, y: radius + 0.5 * hContact)
    let cb = ca + Vec2(x: 1.0, y: 1.0) * ((2.0 * radius + 0.0005) / 2.0.squareRoot())
    let v = Vec2(x: drift, y: 0.0)
    let a = try fanKernel(boundary: circle(center: ca, radius: radius, count: 24), center: ca, mu: 60.0, mass: 1e-4,
                          velocities: Array(repeating: Vec2(x: 0.03, y: -0.01) + v, count: 25), tau: 0.04)
    let b = try fanKernel(boundary: circle(center: cb, radius: radius, count: 24), center: cb, mu: 60.0, mass: 1e-4,
                          velocities: Array(repeating: Vec2(x: -0.08, y: -0.08) + v, count: 25), tau: 0.04)
    var configuration = withFriction()
    configuration.windows = [window]
    var world = try World(bodies: [a, b], configuration: configuration)
    var relative: [[[Vec2]]] = []
    var dissipation: [Double] = []
    var pieces: [WorldSegmentDiagnostic] = []
    for frame in 0..<frames {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess && result.splits == 0, "drift \(drift) frame \(frame) must advance unsplit: \(result.stopReason) splits \(result.splits)")
        let shift = Vec2(x: window.rectangle(at: world.time).left - rect.left, y: 0.0)
        relative.append(world.bodies.map { $0.kernel.state.positions.map { $0 - shift } })
        dissipation.append(result.segments.reduce(0.0) { $0 + $1.frictionDissipation })
        pieces.append(contentsOf: result.segments)
    }
    return (relative, dissipation, pieces)
}

private func testW53FrictionGalilean() throws {
    let frames = 60
    let rest = try galileanRun(drift: 0.0, frames: frames)
    let moving = try galileanRun(drift: 0.4, frames: frames)
    var worst = 0.0
    var scale = 0.0
    for (a, b) in zip(rest.relative, moving.relative) {
        for (pa, pb) in zip(a, b) {
            for (p, q) in zip(pa, pb) { worst = max(worst, (p - q).length) }
        }
    }
    for (first, last) in zip(rest.relative[0], rest.relative[frames - 1]) { scale = max(scale, maxDistance(first, last)) }
    var worstDissipation = 0.0
    for (a, b) in zip(rest.dissipation, moving.dissipation) { worstDissipation = max(worstDissipation, abs(a - b)) }
    let totalDissipation = rest.dissipation.reduce(0.0, +)
    let pieces = rest.pieces + moving.pieces
    let minimum = pieces.map(\.frictionDissipation).min()!
    let crossFrames = rest.pieces.filter { $0.outer.contains { $0.crossRows > 0 } }.count
    let windowFrames = rest.pieces.filter { $0.outer.contains { $0.externalRows > 0 } }.count
    try expect(crossFrames > 0 && windowFrames > 0 && rest.pieces.contains { $0.frictionFrames > 0 } && totalDissipation > 0.0,
               "the fixture must slide on the window and hit the other fan with friction: cross \(crossFrames) window \(windowFrames) dissipation \(totalDissipation)")
    try expect(minimum >= -1e-15, "F3: every piece must book frictionDissipation >= 0: \(minimum)")
    try expect(worst <= 1e-10 * scale, "the relative trajectory must not depend on a common drift: \(worst) m over scale \(scale) m")
    // The slip of a sticking frame is a fraction of eps = 4.2e-7 m taken from positions near 0.2 m in the drifting run, whose
    // rounding (ulp 2.8e-17 m) is about 7e-11 eps per coordinate, so the booked dissipation agrees to about 1e-9, not 1e-10.
    try expect(worstDissipation <= 1e-8 * max(totalDissipation, 1e-300), "frictionDissipation must not depend on a common drift: \(worstDissipation) of \(totalDissipation)")
    print("W53 frames=\(frames) maxRelativeDifference=\(worst)m scale=\(scale)m ratio=\(worst / scale) dissipation=\(totalDissipation)J maxDissipationDifference=\(worstDissipation)J minPieceDissipation=\(minimum) crossPieces=\(crossFrames) windowPieces=\(windowFrames) maxFrictionFrames=\(pieces.map(\.frictionFrames).max()!) maxFrictionRows=\(pieces.flatMap(\.outer).map(\.frictionRows).max()!)")
}

private func testW54FrictionCreepAndSliding() throws {
    let g = 9.81
    let ratio = 0.117
    let mass = 1e-4
    let body = try squareKernel(corner: Vec2(x: 0.0, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 600.0, mass: mass, tau: 0.04)
    let totalMass = mass * Double(body.state.positions.count)
    var configuration = withFriction(balloon: 1.0, window: defaultWindowFriction)
    configuration.ground = Ground(y: 0.0)
    var settled = try World(bodies: [body], configuration: configuration, weightRatios: [ratio])
    for _ in 0..<60 { _ = settled.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -g)) }
    let mu = defaultWindowFriction
    let lambda = totalMass * ratio * g
    let epsilon = configuration.frictionCreepSpeed
    let frozen = settled.frictionFrames(x0: settled.bodies.map(\.kernel.state.positions), external: settled.committedExternal)
    let frozenLambda = frozen.reduce(0.0) { $0 + $1.normalForce }
    try expect(frozen.allSatisfy { $0.kind == .ground && $0.mu == mu } && abs(frozenLambda - lambda) <= 1e-3 * lambda,
               "the settled square's ground frames must carry its weight m r g: \(frozenLambda) vs \(lambda)")
    var report: [String] = []
    var failures: [String] = []
    for load in [0.25, 0.5, 0.9, 1.5] {
        var world = settled
        let gx = load * mu * g
        var velocities: [Double] = []
        var minimum = Double.infinity
        for frame in 0..<60 {
            let result = world.step(dt: frameDt, substeps: 2, gravity: Vec2(x: gx, y: -g))
            try expect(result.stopReason.isSuccess && result.splits == 0, "load \(load) frame \(frame) must advance unsplit: \(result.stopReason)")
            minimum = min(minimum, result.segments.map(\.frictionDissipation).min()!)
            velocities.append(centroidVelocity(world.bodies[0].kernel.state).x)
        }
        try expect(minimum >= -1e-15, "F3 load \(load): frictionDissipation >= 0: \(minimum)")
        if load < 1.0 {
            let expected = epsilon * (1.0 - (1.0 - load).squareRoot())
            let measured = velocities.suffix(20).reduce(0.0, +) / 20.0
            let error = abs(measured - expected) / expected
            report.append("load\(load):creep=\(measured) expected=\(expected) rel=\(error)")
            if error > 0.02 { failures.append("load \(load): creep \(measured) vs \(expected) (\(error))") }
        } else {
            let expected = ratio * (gx - mu * g)
            let measured = (velocities[59] - velocities[39]) / (20.0 * frameDt)
            let error = abs(measured - expected) / expected
            report.append("load\(load):accel=\(measured) expected=\(expected) rel=\(error)")
            if error > 0.02 { failures.append("load \(load): acceleration \(measured) vs \(expected) (\(error))") }
        }
    }
    // The configured creep speed: load 0.5 with v_eps = 5e-4 m/s (five times the default) creeps at 5e-4 (1 - sqrt(0.5)).
    var configured = configuration
    configured.frictionCreepSpeed = 5e-4
    var creepWorld = try World(bodies: [body], configuration: configured, weightRatios: [ratio])
    for _ in 0..<60 { _ = creepWorld.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -g)) }
    var creepVelocities: [Double] = []
    for frame in 0..<60 {
        let result = creepWorld.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.5 * mu * g, y: -g))
        try expect(result.stopReason.isSuccess && result.splits == 0, "v_eps 5e-4 frame \(frame) must advance unsplit: \(result.stopReason)")
        creepVelocities.append(centroidVelocity(creepWorld.bodies[0].kernel.state).x)
    }
    let configuredExpected = configured.frictionCreepSpeed * (1.0 - 0.5.squareRoot())
    let configuredMeasured = creepVelocities.suffix(20).reduce(0.0, +) / 20.0
    let configuredError = abs(configuredMeasured - configuredExpected) / configuredExpected
    report.append("vEps5e-4load0.5:creep=\(configuredMeasured) expected=\(configuredExpected) rel=\(configuredError)")
    if configuredError > 0.02 { failures.append("v_eps 5e-4 load 0.5: creep \(configuredMeasured) vs \(configuredExpected) (\(configuredError))") }
    print("W54 inertia=\(totalMass)kg weight=\(totalMass * ratio)kg lambda=\(lambda)N frozenLambda=\(frozenLambda)N frames=\(frozen.count) \(report.joined(separator: " "))")
    try expect(failures.isEmpty, "creep and sliding must follow v_eps(1-sqrt(1-F/(mu lambda))) and (F-mu lambda)/m: \(failures)")
}

/// The square body resting on a window's top edge; the window stands still for `still` s and then translates at `speed`.
/// Per frame: the centroid velocity and the largest bottom-vertex speed relative to the window. Ledger over the frames
/// from `ledgerFrom` on: `residual` = Delta KE + Delta Pi - gravity work + drag + material + friction dissipation -
/// external work, re-split and admission inputs - friction input work, `frictionInput` the booked frictionInputWork and
/// `balance` the residual without it.
private func windowCarryRun(mu: Double, speed: Double, still: Double, frames: Int, ledgerFrom: Int = 0) throws -> (vcm: [Double], slip: [Double], minimum: Double, residual: Double, frictionInput: Double, balance: Double) {
    let rect = WindowRectangle(left: -0.1, right: 0.1, bottom: -0.02, top: 0.0)
    let moved = WindowRectangle(left: rect.left + speed, right: rect.right + speed, bottom: rect.bottom, top: rect.top)
    let window = KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: still, rectangle: rect), WindowKeyframe(time: still + 1.0, rectangle: moved)])
    let body = try squareKernel(corner: Vec2(x: -0.005, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 600.0, mass: 1e-4, tau: 0.04)
    var configuration = withFriction(window: mu)
    configuration.windows = [window]
    var world = try World(bodies: [body], configuration: configuration)
    let gravity = Vec2(x: 0.0, y: -9.81)
    let masses = body.state.inverseMasses.map { 1.0 / $0 }
    func kinetic() -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
    var start = body.state.positions
    var kinetic0 = kinetic()
    var stored0 = world.storedEnergy(positions: [start])
    var dissipation = 0.0
    var input = 0.0
    var frictionInput = 0.0
    var vcm: [Double] = []
    var slip: [Double] = []
    var minimum = Double.infinity
    for frame in 0..<frames {
        if frame == ledgerFrom {
            start = world.bodies[0].kernel.state.positions
            kinetic0 = kinetic()
            stored0 = world.storedEnergy(positions: [start])
        }
        let result = world.step(dt: frameDt, substeps: 2, gravity: gravity)
        try expect(result.stopReason.isSuccess && result.splits == 0, "mu \(mu) frame \(frame) must advance unsplit: \(result.stopReason)")
        minimum = min(minimum, result.segments.map(\.frictionDissipation).min()!)
        for segment in result.segments where frame >= ledgerFrom {
            dissipation += segment.dragDissipation + segment.materialDissipation + segment.frictionDissipation
            input += segment.externalWork + segment.resampleEnergy + segment.admissionEnergy
            frictionInput += segment.frictionInputWork
        }
        let state = world.bodies[0].kernel.state
        let windowSpeed = world.time > still + 1e-12 ? speed : 0.0
        vcm.append(centroidVelocity(state).x)
        slip.append((0...4).map { abs(state.velocities[$0].x - windowSpeed) }.max()!)
    }
    let end = world.bodies[0].kernel.state.positions
    let gravityWork = zip(zip(end, start), masses).reduce(0.0) { $0 + $1.1 * Vec2.dot(gravity, $1.0.0 - $1.0.1) }
    let balance = (kinetic() - kinetic0) + (world.storedEnergy(positions: [end]) - stored0) - gravityWork + dissipation - input
    return (vcm, slip, minimum, balance - frictionInput, frictionInput, balance)
}

/// A 48-gon fan (bottom edge flat on the window top, stiff material) on a symmetric window that stands still for 6 frames
/// and then translates at `speed`: per frame the centroid velocity, the lowest boundary vertex velocity relative to the
/// window, and V/(1 + M R^2/I) with I about the centroid and R from the centroid to the lowest point.
private func windowRollRun(speed: Double, frames: Int) throws -> (vcm: [Double], slip: [Double], expected: [Double]) {
    let radius = 0.005
    let count = 48
    let half = Double.pi / Double(count)
    let still = 6.0 * frameDt
    let rect = WindowRectangle(left: -0.05, right: 0.05, bottom: -0.02, top: 0.0)
    let moved = WindowRectangle(left: rect.left + speed, right: rect.right + speed, bottom: rect.bottom, top: rect.top)
    let window = KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: still, rectangle: rect), WindowKeyframe(time: still + 1.0, rectangle: moved)])
    let center = Vec2(x: 0.0, y: radius * cos(half) + 0.5 * hContact)
    let boundary = (0..<count).map { k in center + Vec2(x: cos(2.0 * half * Double(k) + half), y: sin(2.0 * half * Double(k) + half)) * radius }
    let body = try fanKernel(boundary: boundary, center: center, mu: 600.0, mass: 1e-4)
    var configuration = withFriction()
    configuration.windows = [window]
    var world = try World(bodies: [body], configuration: configuration)
    var vcm: [Double] = [], slip: [Double] = [], expected: [Double] = []
    for frame in 0..<frames {
        let result = world.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -9.81))
        try expect(result.stopReason.isSuccess && result.splits == 0, "rolling frame \(frame) must advance unsplit: \(result.stopReason)")
        let state = world.bodies[0].kernel.state
        let c = state.positions.reduce(Vec2.zero, +) / Double(state.positions.count)
        var inertia = 0.0
        for p in state.positions { inertia += 1e-4 * (p - c).lengthSquared }
        let bottom = (0..<count).min { state.positions[$0].y < state.positions[$1].y }!
        let r = c.y - state.positions[bottom].y
        vcm.append(centroidVelocity(state).x)
        slip.append(state.velocities[bottom].x - (world.time > still + 1e-12 ? speed : 0.0))
        expected.append(speed / (1.0 + 1e-4 * Double(state.positions.count) * r * r / inertia))
    }
    return (vcm, slip, expected)
}

private func testW55WindowCarriesBlock() throws {
    let speed = 0.05
    let still = 6.0 * frameDt
    let frames = 30
    let mu = defaultWindowFriction
    let g = 9.81
    let carried = try windowCarryRun(mu: mu, speed: speed, still: still, frames: frames)
    let frictionless = try windowCarryRun(mu: 0.0, speed: speed, still: still, frames: frames)
    // The window jumps to V at frame 6; the block first slides with acceleration mu g (mu g dt < V), then sticks: from
    // 0.05 s after the step its bottom vertices move with the window up to the creep speed (< v_eps).
    let slidingSpeed = carried.vcm[6] - carried.vcm[5]
    let slidingError = abs(slidingSpeed - mu * g * frameDt) / (mu * g * frameDt)
    let stuck = (12..<frames).map { carried.slip[$0] }.max()!
    let frictionlessSpeed = frictionless.vcm.map(abs).max()!
    // Ledger closure with a moving window and friction: the block settles on the still window for 0.5 s, then the window
    // moves at 0.2 m/s for 0.25 s and carries it (sliding, then sticking). From the step on, the window's work through
    // friction (frictionInputWork) closes the balance up to implicit-Euler numerical dissipation (residual <= 0); without
    // it the balance shows the input as energy created. Without friction the row is exactly 0 (the frictionless residual is
    // printed only: the window's quadrature nodes sliding under the block give it a small end-point-rule term of either sign).
    let ledger = try windowCarryRun(mu: mu, speed: 0.2, still: 60.0 * frameDt, frames: 90, ledgerFrom: 60)
    let ledgerFrictionless = try windowCarryRun(mu: 0.0, speed: 0.2, still: 60.0 * frameDt, frames: 90, ledgerFrom: 60)
    print("W55 ledger: residual=\(ledger.residual) frictionInputWork=\(ledger.frictionInput) balanceWithoutFrictionInput=\(ledger.balance) finalVcm=\(ledger.vcm.last!) frictionlessResidual=\(ledgerFrictionless.residual) frictionlessFrictionInput=\(ledgerFrictionless.frictionInput)")
    try expect(ledger.frictionInput > 0.0 && ledger.residual <= 0.0 && abs(ledger.residual) <= 0.1 * ledger.frictionInput,
               "mu_w = 0.375: with the friction input the residual must be small numerical dissipation: residual \(ledger.residual) input \(ledger.frictionInput)")
    try expect(ledger.balance >= 10.0 * abs(ledger.residual), "mu_w = 0.375: without the friction input the balance must not close: \(ledger.balance) vs residual \(ledger.residual)")
    try expect(ledgerFrictionless.frictionInput == 0.0, "mu_w = 0: no friction input: \(ledgerFrictionless.frictionInput)")
    print("W55 V=\(speed) firstFrameGain=\(slidingSpeed) expected(mu g dt)=\(mu * g * frameDt) rel=\(slidingError) maxSlipAfter0.05s=\(stuck) frictionlessMaxVcm=\(frictionlessSpeed) minPieceDissipation=\(min(carried.minimum, frictionless.minimum)) vcm=\(carried.vcm.suffix(24).map { String(format: "%.5f", $0) }.joined(separator: ",")) frictionlessVcm=\(frictionless.vcm.map { String(format: "%.1e", $0) }.joined(separator: ","))")
    try expect(min(carried.minimum, frictionless.minimum) >= -1e-15, "F3: frictionDissipation >= 0")
    try expect(slidingError <= 0.02, "mu_w = 0.375: the block must first slide with acceleration mu g: \(slidingSpeed) vs \(mu * g * frameDt)")
    try expect(stuck <= 1e-4, "mu_w = 0.375: after the sliding phase the block must move with the window (creep < v_eps): \(stuck) m/s")
    // Without friction a collinear quadrature node of the moving window that passes under the block's bottom corner pushes
    // it through the reverse integral I(W->A) (a frictionless phase 2 property): one kick of 4e-4 m/s at frame 17.
    try expect(frictionlessSpeed <= 0.02 * speed, "mu_w = 0: the window must slide under the block: \(frictionlessSpeed) m/s")
    // A disc on the moving window: the contact point takes the window speed (no slip) and right after the step the centroid
    // moves at V/(1 + M R^2/I) (rolling); later the polygon's vertex impacts bring it toward V (not checked).
    let roll = try windowRollRun(speed: speed, frames: 18)
    let early = (6..<9).map { roll.vcm[$0] }.reduce(0.0, +) / 3.0
    let expected = (6..<9).map { roll.expected[$0] }.reduce(0.0, +) / 3.0
    let rollSlip = (6..<18).map { abs(roll.slip[$0]) }.max()!
    print("W55 disc: earlyVcm=\(early) expected V/(1+MR^2/I)=\(expected) rel=\(early / expected - 1.0) maxContactSlip=\(rollSlip)")
    try expect(abs(early / expected - 1.0) <= 0.15, "mu_w = 0.375: the disc must start rolling at V/(1+MR^2/I): \(early) vs \(expected)")
    try expect(rollSlip <= 0.1 * speed, "mu_w = 0.375: the disc's contact point must move with the window: \(rollSlip) m/s")
}

private func testW56FrictionOffIsBitwise() throws {
    var zero = WorldConfiguration(boundaryDrag: .decision270)
    zero.balloonFriction = 0.0
    zero.windowFriction = 0.0
    zero.frictionCreepSpeed = 5e-4
    let base = try perfScenario()
    let off = try perfScenario(zero)
    try expect(off.hashes == base.hashes && off.state == base.state && off.solver == base.solver && off.diagnostic == base.diagnostic,
               "mu = 0 must leave every frame bitwise the frictionless World")
    let pieces = off.segments.flatMap { $0 }
    try expect(pieces.allSatisfy { $0.frictionFrames == 0 && $0.frictionDissipation == 0.0 } && pieces.flatMap(\.outer).allSatisfy { $0.frictionRows == 0 },
               "mu = 0 must build no friction frame or row")
    let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
    var rejected = 0
    for (balloon, window, creep) in [(-0.1, 0.0, 1e-4), (0.0, Double.nan, 1e-4), (Double.infinity, 0.0, 1e-4), (1.0, 0.375, 0.0), (1.0, 0.375, -1e-4)] {
        var configuration = WorldConfiguration(boundaryDrag: .decision270)
        configuration.balloonFriction = balloon
        configuration.windowFriction = window
        configuration.frictionCreepSpeed = creep
        do { _ = try World(bodies: [body], configuration: configuration) } catch WorldInputError.invalidFriction { rejected += 1 }
    }
    try expect(rejected == 5, "negative, non-finite coefficients and a non-positive creep speed must be rejected: \(rejected)/5")
    try expect(abs(FrictionCoefficient.mu(slider: 80.0) - 1.0) <= 1e-12 && abs(FrictionCoefficient.mu(slider: 60.0) - 0.375) <= 1e-12 && abs(FrictionCoefficient.mu(slider: 100.0) - 24.75) <= 1e-12,
               "Q13 mapping with mu_cap at slider 100")
    print("W56 frames=\(off.hashes.count) finalStateHash=\(off.hashes.last!) bitwise=true frictionFrames=0 rejected=\(rejected)/5")
}

private func testW57FrictionFramesPieceRules() throws {
    // (a) With friction on, the perf scenario (two fans, ground, moving wall, grab, fill) advances; frames of all three
    // kinds, in ascending order, from the committed start; the seed of the first piece does not see friction.
    let on = try perfScenario(withFriction())
    let base = try perfScenario()
    let pieces = on.segments.flatMap { $0 }
    try expect(pieces.allSatisfy { $0.frictionDissipation >= -1e-15 }, "F3: frictionDissipation >= 0")
    try expect(pieces.contains { $0.frictionFrames > 0 } && pieces.flatMap(\.outer).contains { $0.frictionRows > 0 },
               "the scenario must build friction frames and rows")
    let first = on.segments[0][0], firstBase = base.segments[0][0]
    try expect(first.seedRounds == firstBase.seedRounds && first.seedConstraints == firstBase.seedConstraints,
               "the seed must not see friction: rounds \(first.seedRounds)/\(firstBase.seedRounds) constraints \(first.seedConstraints)/\(firstBase.seedConstraints)")
    let world = on.world
    let frames = world.frictionFrames(x0: world.bodies.map(\.kernel.state.positions), external: world.committedExternal)
    var kinds: [WorldFrictionFrame.Kind: Int] = [:]
    for frame in frames { kinds[frame.kind, default: 0] += 1 }
    for (a, b) in zip(frames, frames.dropFirst()) {
        try expect(a.key.lexicographicallyPrecedes(b.key), "frames must be in strictly ascending (owner, source, target) order: \(a.key) \(b.key)")
    }
    try expect(kinds[.cross, default: 0] > 0 && kinds[.ground, default: 0] > 0 && Set(frames.map { $0.key[0] }).count >= 2,
               "the end state must have cross and ground frames of both bodies: \(kinds)")
    // (b) A deferred pair has no friction: the W35 window inserted around a body resting on the ground; while the pair is
    // deferred, the World with friction moves bitwise as the same World without the window.
    let g = Vec2(x: 0.0, y: -9.80665)
    let radius = 0.005
    let center = Vec2(x: 0.0, y: radius + 2.0 * hContact)
    let body = try fanKernel(boundary: circle(center: center, radius: radius, count: 16), center: center, mu: 60.0, mass: 1e-4, tau: 0.04)
    var configuration = withFriction()
    configuration.ground = Ground(y: 0.0)
    let start = WindowRectangle(left: -0.06, right: circle(center: center, radius: radius, count: 16)[3].x + 0.005 + 0.5 * hContact, bottom: -0.01, top: 0.03)
    func shifted(_ dx: Double) -> WindowRectangle { WindowRectangle(left: start.left + dx, right: start.right + dx, bottom: start.bottom, top: start.top) }
    let window = KinematicWindow(radius: 0.0, keyframes: [WindowKeyframe(time: 0.0, rectangle: start), WindowKeyframe(time: 20.0 * hSegment, rectangle: shifted(-0.025))])
    var deferred = try World(bodies: [body], configuration: configuration)
    var reference = try World(bodies: [body], configuration: configuration)
    let external = try deferred.insertWindow(window)
    var deferredPieces = 0
    var externalFrames = 0
    var groundFrames = 0
    for frame in 0..<5 {
        let x0 = deferred.bodies.map(\.kernel.state.positions)
        let built = deferred.frictionFrames(x0: x0, external: deferred.committedExternal)
        externalFrames += built.filter { $0.kind == .external }.count
        groundFrames += built.filter { $0.kind == .ground }.count
        let result = deferred.step(gravity: g)
        _ = reference.step(gravity: g)
        try expect(result.stopReason.isSuccess, "deferred frame \(frame) must advance")
        try expect(!deferred.pairAdmitted[0][external], "the window must still be deferred at frame \(frame)")
        deferredPieces += result.segments.count
        try expect(deferred.bodies[0].kernel.state.positions == reference.bodies[0].kernel.state.positions
                   && deferred.bodies[0].kernel.state.velocities == reference.bodies[0].kernel.state.velocities,
                   "frame \(frame): a deferred pair must not add friction (bitwise as without the window)")
    }
    try expect(externalFrames == 0 && groundFrames > 0, "a deferred pair builds no frame while the ground does: external \(externalFrames) ground \(groundFrames)")
    // (c) One coefficient 0: two touching squares on the ground build only ground frames with the balloon coefficient 0
    // and only cross frames with the window coefficient 0.
    var split: [String] = []
    for (balloon, window) in [(0.0, defaultWindowFriction), (defaultBalloonFriction, 0.0)] {
        let pair = try mixedSquarePair(withFriction(balloon: balloon, window: window), ground: true)
        let built = pair.frictionFrames(x0: pair.bodies.map(\.kernel.state.positions), external: pair.committedExternal)
        let cross = built.filter { $0.kind == .cross }.count
        let ground = built.filter { $0.kind == .ground }.count
        split.append("(\(balloon),\(window)):cross=\(cross),ground=\(ground)")
        try expect(balloon == 0.0 ? cross == 0 && ground > 0 : cross > 0 && ground == 0,
                   "balloon \(balloon) window \(window): a zero coefficient drops only its own contacts: cross \(cross) ground \(ground)")
    }
    print("W57 pieces=\(pieces.count) maxFrames=\(pieces.map(\.frictionFrames).max()!) endKinds=\(kinds.map { "\($0.key):\($0.value)" }.sorted()) seedRounds=\(first.seedRounds) seedConstraints=\(first.seedConstraints) deferredPieces=\(deferredPieces) groundFramesWhileDeferred=\(groundFrames) oneZero=\(split.joined(separator: " "))")
}

/// The phase 2 D13 rebound (two round normal head-on at 0.5 m/s each, 20 mm apart, zero gravity, no drag, tau 0.04, round
/// inertial mass) with the balloon friction `balloon` (default slider 80), `frames` frames of two pieces, Newton outer
/// cap `cap` (nil: the World default C = 64). Migration of the Newton outer cap (design
/// docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 4.1): the earlier `budget` parameter set the truncating
/// outer budget; the budget 64 reference is now the cap 64 and the budget 8 runs take the default.
private func frictionRebound(cap: Int? = nil, frames: Int, balloon: Double = defaultBalloonFriction) throws -> (restitution: Double, pieces: [WorldSegmentDiagnostic], world: World, steps: [WorldStepResult]) {
    var world = try reboundWorld(cap: cap, balloon: balloon)
    var pieces: [WorldSegmentDiagnostic] = []
    var steps: [WorldStepResult] = []
    for frame in 0..<frames {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "cap \(cap ?? world.configuration.outerIterationCap) frame \(frame) must advance: \(result.stopReason)")
        pieces.append(contentsOf: result.segments)
        steps.append(result)
    }
    return (centroidVelocity(world.bodies[1].kernel.state).x - centroidVelocity(world.bodies[0].kernel.state).x, pieces, world, steps)
}

/// The World of `frictionRebound` before its first frame.
private func reboundWorld(cap: Int? = nil, balloon: Double) throws -> World {
    let asset = try loadAsset("round")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/round-standard-mass.json"))) as! [String: Any]
    let inertial = (json["inertial_mass_kg"] as! NSNumber).doubleValue
    let base = asset.materialNormal
    let maxX = asset.rings[0].indices.map { base[$0].x }.max()!, minX = asset.rings[0].indices.map { base[$0].x }.min()!
    let a = try assetKernel(asset, velocity: Vec2(x: 0.5, y: 0.0), totalMass: inertial)
    let b = try assetKernel(asset, positions: base.map { $0 + Vec2(x: maxX - minX + 0.020, y: 0.0) }, velocity: Vec2(x: -0.5, y: 0.0), totalMass: inertial)
    var configuration = withFriction(balloon: balloon)
    if let cap { configuration.outerIterationCap = cap }
    return try World(bodies: [a, b], configuration: configuration)
}

/// Advances `world` by `pieces` pieces of hSegment through `advanceSegment` (no keyframe lies inside a piece) and, for
/// every converged piece with friction frames, restarts Newton from the committed x1 toward the same inertial target on
/// the objective with the frames frozen at x0, built here from the World before the piece. Returns the largest move of a
/// restart over all particles, the largest change of a frozen frame's slip, the number of checked pieces and the most outer
/// iterations of a restart.
private func frozenObjectiveStationarity(_ world: inout World, pieces: Int, gravity: Vec2) throws -> (worst: Double, worstSlip: Double, checked: Int, maxOuter: Int) {
    let h = hSegment
    var worst = 0.0
    var worstSlip = 0.0
    var checked = 0
    var maxOuter = 0
    for piece in 0..<pieces {
        let before = world
        let t1 = world.time + h
        let intervals = world.configuration.windows.map { $0.interval(at: world.time + 0.5 * h) }
        let frames0 = world.externalFrames(offsets: world.obstacleOffsets, time: world.time, intervals: intervals)
        let frames1 = world.externalFrames(offsets: world.configuration.obstacles.map { $0.offset(at: t1) }, time: t1, intervals: intervals)
        let x0 = world.bodies.map(\.kernel.state.positions)
        let y = world.bodies.map { $0.kernel.globalInertialTarget(h: h, gravity: gravity * $0.weightRatio) }
        let frames = world.frictionFrames(x0: x0, external: frames0)
        guard case .committed(let diagnostic) = world.advanceSegment(h: h, gravity: gravity, splitDepth: 0) else {
            throw TestFailure.assertion("piece \(piece) must commit unsplit")
        }
        try expect(diagnostic.frictionFrames == frames.count, "piece \(piece): the piece must use the frames of its start: \(diagnostic.frictionFrames) vs \(frames.count)")
        if diagnostic.stopReason != .converged || frames.isEmpty { continue }
        let x1 = world.bodies.map(\.kernel.state.positions)
        let restart = before.solveSegment(initialIterate: x1, inertialTarget: y, h: h, external: frames1, friction: frames)
        try expect(restart.stopReason == .converged, "piece \(piece): the restart must converge: \(restart.stopReason)")
        maxOuter = max(maxOuter, restart.outer.count)
        for b in x1.indices { worst = max(worst, maxDistance(restart.positions[b], x1[b])) }
        let layout = world.makeLayout(bodyIndices: Array(world.bodies.indices), external: frames1)
        let p1 = world.islandPositions(layout: layout, bodyPositions: x1, external: frames1)
        let p2 = world.islandPositions(layout: layout, bodyPositions: restart.positions, external: frames1)
        for frame in frames { worstSlip = max(worstSlip, abs(frameSlip(frame, layout: layout, positions: p2) - frameSlip(frame, layout: layout, positions: p1))) }
        checked += 1
    }
    return (worst, worstSlip, checked, maxOuter)
}

private func testW59ConvergedPieceIsFrozenStationaryPoint() throws {
    // A converged piece with friction must end at a stationary point of its objective with the frames frozen at x0 (lambda,
    // n, t and beta of the piece start, design A.2): Newton restarted there converges in its first outer iteration, changes
    // no frozen frame's slip by more than the slip tolerance 1e-3 eps = 4.2e-10 m and moves no particle by more than the
    // displacement tolerance 1e-7 m (frames refreshed inside the piece end elsewhere: red control RA15 takes n and t from
    // the frames at the seed z, and the rebound restart then changes a slip by 7.2e-9 m in two outers). Fixtures: (a) the
    // W55 block on the window that starts to move at 0.05 s (window frames with W1 != W0, sliding and sticking), (b) the NB3 (formerly W58)
    // rebound (cross frames through the impact), (c) the W54 square dropped 0.5h onto the ground with a lateral load of
    // half the sliding limit.
    var report: [String] = []
    var worst = 0.0
    var worstSlip = 0.0
    var total = 0
    var maxOuter = 0
    do {
        let rect = WindowRectangle(left: -0.1, right: 0.1, bottom: -0.02, top: 0.0)
        let moved = WindowRectangle(left: rect.left + 0.05, right: rect.right + 0.05, bottom: rect.bottom, top: rect.top)
        let still = 6.0 * frameDt
        let window = KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: still, rectangle: rect), WindowKeyframe(time: still + 1.0, rectangle: moved)])
        let body = try squareKernel(corner: Vec2(x: -0.005, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 600.0, mass: 1e-4, tau: 0.04)
        var configuration = withFriction()
        configuration.windows = [window]
        var world = try World(bodies: [body], configuration: configuration)
        let result = try frozenObjectiveStationarity(&world, pieces: 40, gravity: Vec2(x: 0.0, y: -9.81))
        report.append("window[checked=\(result.checked) worstMove=\(result.worst) worstSlip=\(result.worstSlip) maxOuter=\(result.maxOuter)]")
        worst = max(worst, result.worst)
        worstSlip = max(worstSlip, result.worstSlip)
        total += result.checked
        maxOuter = max(maxOuter, result.maxOuter)
        try expect(result.checked >= 20, "window: the fixture must have converged friction pieces: \(result.checked)")
    }
    do {
        var world = try reboundWorld(balloon: defaultBalloonFriction)
        let result = try frozenObjectiveStationarity(&world, pieces: 32, gravity: .zero)
        report.append("rebound[checked=\(result.checked) worstMove=\(result.worst) worstSlip=\(result.worstSlip) maxOuter=\(result.maxOuter)]")
        worst = max(worst, result.worst)
        worstSlip = max(worstSlip, result.worstSlip)
        total += result.checked
        maxOuter = max(maxOuter, result.maxOuter)
        try expect(result.checked >= 4, "rebound: the impact must have converged friction pieces: \(result.checked)")
    }
    do {
        let g = 9.81
        let body = try squareKernel(corner: Vec2(x: 0.0, y: 0.5 * hContact), side: 0.01, perSide: 4, mu: 600.0, mass: 1e-4, tau: 0.04)
        var configuration = withFriction()
        configuration.ground = Ground(y: 0.0)
        var world = try World(bodies: [body], configuration: configuration, weightRatios: [0.117])
        let result = try frozenObjectiveStationarity(&world, pieces: 40, gravity: Vec2(x: 0.5 * defaultWindowFriction * g, y: -g))
        report.append("ground[checked=\(result.checked) worstMove=\(result.worst) worstSlip=\(result.worstSlip) maxOuter=\(result.maxOuter)]")
        worst = max(worst, result.worst)
        worstSlip = max(worstSlip, result.worstSlip)
        total += result.checked
        maxOuter = max(maxOuter, result.maxOuter)
        try expect(result.checked >= 20, "ground: the fixture must have converged friction pieces: \(result.checked)")
    }
    print("W59 \(report.joined(separator: " ")) checked=\(total) worstRestartMove=\(worst)m worstSlipChange=\(worstSlip)m maxOuter=\(maxOuter)")
    let slipTolerance = World.frictionCorrectionFraction * FrictionCoefficient.defaultCreepSpeed * hSegment
    try expect(maxOuter == 1 && worstSlip <= slipTolerance && worst <= Kernel.globalMaterialCorrectionTolerance,
               "a converged piece must end at a stationary point of the objective frozen at x0: restart slip change \(worstSlip) m, move \(worst) m, outer \(maxOuter)")
}

private func testW61RoundingFloorConvergence() throws {
    // The P3-A treble max landing (the runner's 271 construction: shared inflation reference with knot distance rows, fill
    // 1, standard inertial mass, asset air drag, tau 0.04, weight/inertia ratio; lowest point 20 mm above the ground, default
    // friction) for 130 frames. Without the rounding-floor convergence of solveIsland (a feasible exact full step at most
    // 1e-7 m whose line search finds no energy decrease) the piece at frame 126 stalls; with it every piece commits
    // unsplit and every converged piece ends at a stationary point of its frozen objective: the restart of W59 converges
    // and moves by at most the floor's bound 1e-7 m (a piece converged on the floor can take a second restart outer, and
    // its slip change can exceed 1e-3 eps, so neither is required here).
    let asset = try loadAsset("treble")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/treble-standard-mass.json"))) as! [String: Any]
    let inertial = (json["inertial_mass_kg"] as! NSNumber).doubleValue
    let airDrag = 0.5 * (json["default_air_density_kg_m3"] as! NSNumber).doubleValue * 0.47 * (json["normal_net_area_m2"] as! NSNumber).doubleValue
    let ratio = (json["weight_to_inertia_ratio"] as! NSNumber).doubleValue
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    let masses = asset.materialMasses.map { $0 * inertial / latexMass }
    let keyframe = asset.materialPositions(for: .max)
    let center = zip(keyframe, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / inertial
    var particles = asset.makeMaterialState(frame: .max)
    // The runner's rotation by 0 about the mass centroid, kept for the same rounding.
    particles.positions = keyframe.map { center + Vec2(x: cos(0.0) * ($0 - center).x - sin(0.0) * ($0 - center).y, y: sin(0.0) * ($0 - center).x + cos(0.0) * ($0 - center).y) + .zero }
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    particles.velocities = Array(repeating: .zero, count: particles.positions.count)
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(1.0)
    var configuration = withFriction()
    configuration.ground = Ground(y: particles.positions.map(\.y).min()! - 0.020)
    var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [ratio])
    let result = try frozenObjectiveStationarity(&world, pieces: 260, gravity: Vec2(x: 0.0, y: -9.80665))
    print("W61 pieces=260 checked=\(result.checked) worstRestartMove=\(result.worst)m worstSlipChange=\(result.worstSlip)m maxOuter=\(result.maxOuter) groundY=\(configuration.ground!.y)")
    try expect(result.checked >= 200, "the landing must have converged friction pieces: \(result.checked)")
    try expect(result.worst <= Kernel.globalMaterialCorrectionTolerance, "a converged piece must end at a stationary point of its frozen objective: \(result.worst) m, outer \(result.maxOuter)")
}

private func testW60SlipStatePredictionPasses() throws {
    // frictionDirection on a constructed island: one free particle pulled toward a target displacement u by a quadratic
    // K/2 |d - u|^2 (the other particles held by the same K at rest) with two sliding frames on it, A along t_A = (1, 0)
    // with a large mu lambda and B along t_B = (-1, 1)/sqrt(2) with a small one, both at s = 2 eps. The exact step carries
    // A through its well but leaves B outside; with A on its sticking quadratic the step moves B into its well, so the
    // prediction needs a second pass. The returned direction must model both frames and equal the minimizer of the
    // quadratic model with both frames sticking (solved here in closed form).
    let world = try World(bodies: [try squareKernel(corner: .zero, side: 0.01, perSide: 4, mu: 600.0, mass: 1e-4)], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let layout = world.makeLayout(bodyIndices: [0])
    let positions = world.islandPositions(layout: layout, bodyPositions: world.bodies.map(\.kernel.state.positions))
    let h = hSegment
    let epsilon = FrictionCoefficient.defaultCreepSpeed * h
    let k = 1.0
    let tA = Vec2(x: 1.0, y: 0.0)
    let tB = Vec2(x: -1.0, y: 1.0) * (1.0 / 2.0.squareRoot())
    let forceA = 5.0 * k * epsilon, forceB = 0.1 * k * epsilon
    let slipA = 2.0 * epsilon, slipB = 2.0 * epsilon
    let u = (Vec2(x: -3.0, y: -4.0) * epsilon) + (tA * forceA + tB * forceB) * (1.0 / k)
    let particle = 0
    let base = layout.dofByParticle[particle]
    func row(_ t: Vec2, slip: Double, force: Double) -> FrictionRow {
        FrictionRow(
            frame: FrictionFrame(particles: [particle], coefficients: [1.0], startPositions: [positions[particle] - t * slip],
                                 normal: Vec2(x: -t.y, y: t.x), tangent: t, normalForce: force),
            mu: 1.0, h: h
        )
    }
    let rows = [row(tA, slip: slipA, force: forceA), row(tB, slip: slipB, force: forceB)]
    var system = emptySystem(layout.dofCount)
    system.baseDiagonal = Array(repeating: k, count: layout.dofCount)
    for (dof, value) in [(base, -k * u.x), (base + 1, -k * u.y)] {
        system.gradient[dof] = value
        system.baseGradient[dof] = value
    }
    try expect(World.addFriction(rows, positions: positions, layout: layout, to: &system) == 0, "both frames must start on the sliding branch")
    guard var pattern = Kernel.makeGlobalSparsePattern(rowDOFs: [], dofCount: layout.dofCount, includeDragCoupling: false) else {
        throw TestFailure.assertion("diagonal pattern")
    }
    defer { WorldPatternCache.release(pattern) }
    let exact = Kernel.solveSparsePositiveDefinite(system: system, pattern: &pattern, residualCheck: false)!.solution
    let dExact = Vec2(x: exact[base], y: exact[base + 1])
    let nextA = slipA + Vec2.dot(tA, dExact), nextB = slipB + Vec2.dot(tB, dExact)
    // Fixture: the exact step flips A and leaves B on its side outside the well.
    try expect(nextA * slipA <= 0.0 && nextB * slipB > 0.0 && abs(nextB) >= epsilon, "fixture: exact step A \(nextA / epsilon) eps, B \(nextB / epsilon) eps")
    // Fixture: with A alone on its sticking quadratic, B enters its well (closed form; only the x row couples to A).
    let dxA = (k * u.x - 2.0 * forceA * slipA / epsilon - forceB * tB.x) / (k + 2.0 * forceA / epsilon)
    let dyA = u.y - forceB * tB.y / k
    let secondB = slipB + Vec2.dot(tB, Vec2(x: dxA, y: dyA))
    try expect(abs(secondB) < epsilon, "fixture: with A sticking B must enter its well: \(secondB / epsilon) eps")
    let direction = world.frictionDirection(system: system, friction: rows, positions: positions, layout: layout, pattern: &pattern, exact: exact)
    // Both frames sticking: [K I + c_A t_A t_A^T + c_B t_B t_B^T] d = K u - c_A s_A t_A - c_B s_B t_B, c = 2 mu lambda/eps.
    let cA = 2.0 * forceA / epsilon, cB = 2.0 * forceB / epsilon
    let m11 = k + cA * tA.x * tA.x + cB * tB.x * tB.x, m12 = cA * tA.x * tA.y + cB * tB.x * tB.y, m22 = k + cA * tA.y * tA.y + cB * tB.y * tB.y
    let r = u * k - tA * (cA * slipA) - tB * (cB * slipB)
    let det = m11 * m22 - m12 * m12
    let expected = Vec2(x: (m22 * r.x - m12 * r.y) / det, y: (m11 * r.y - m12 * r.x) / det)
    let got = Vec2(x: direction.solution[base], y: direction.solution[base + 1])
    let others = direction.solution.indices.filter { $0 != base && $0 != base + 1 }.map { abs(direction.solution[$0]) }.max()!
    print("W60 exact(A,B)=(\(nextA / epsilon),\(nextB / epsilon))eps withAsticking B=\(secondB / epsilon)eps predicted=\(direction.predicted) direction=(\(got.x / epsilon),\(got.y / epsilon))eps expected=(\(expected.x / epsilon),\(expected.y / epsilon))eps relError=\((got - expected).length / expected.length) others=\(others)")
    try expect(direction.predicted == 2, "the prediction must reach B in a second pass: \(direction.predicted) frames predicted")
    try expect((got - expected).length <= 1e-9 * expected.length && others == 0.0, "the direction must minimize the model with both frames sticking: \(got) vs \(expected)")
}

#endif

// MARK: Phase 3 B hand gates G1-G9 (design B.4; G8 and G9 are the ledger and interface gates of this batch)

private let gStandard = 9.81

/// Soft disc for the hand gates: 24-gon of radius 20 mm fanned to its centre, mu 60 N/m, 2 g per particle (M = 0.05 kg:
/// k = 33.8 N/m, c = 2.34 N s/m, F = F_d = 2 N), tau 0.04.
private func handDisc(center: Vec2 = .zero, fixed: Set<Int> = [], airDrag: Double = 0.0) throws -> Kernel {
    try fanKernel(boundary: circle(center: center, radius: 0.02, count: 24), center: center, mu: 60.0, mass: 2e-3, fixed: fixed, airDrag: airDrag, tau: 0.04)
}

private func handGrabAt(_ kernel: Kernel, vertex: Int, target: Vec2? = nil) -> HandAnchor {
    var anchor = HandAnchor.grab(kernel: kernel, point: kernel.state.positions[vertex], gravity: gStandard)
    anchor.target = target ?? anchor.anchor(positions: kernel.state.positions)
    return anchor
}

private func massCentroid(_ state: ParticleState) -> (centroid: Vec2, mass: Double) {
    var total = 0.0
    var sum = Vec2.zero
    for (p, inverse) in zip(state.positions, state.inverseMasses) where inverse > 0.0 {
        total += 1.0 / inverse
        sum += p / inverse
    }
    return (sum / total, total)
}

private func testG1HandDerivativesInWorld() throws {
    // World wiring of E_grab and D_hand: the grabbed body is the second of a two-body island layout and has a fixed particle
    // inside the anchor support; the energy added to the assembled system equals the closed-form Huber values, its gradient
    // matches central differences, C1 at the kink, two Schur rows per term inside the kink and one beyond, all with positive
    // curvature. A hold-mode target move checks that the damping target is a(x0) + (g1 - g0).
    let a = try handDisc()
    let b = try handDisc(center: Vec2(x: 0.2, y: 0.0), fixed: [1])
    let base = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let layout = base.makeLayout(bodyIndices: [0, 1])
    let x0 = base.bodies.map(\.kernel.state.positions)
    var anchor = handGrabAt(b, vertex: 0)
    // Coefficients (1.x): k = 26^2 M, c = 2*0.9*26 M, F = F_d = max(2 N, M g); M = 25 * 2 g minus the fixed particle.
    let mass = 24.0 * 2e-3
    try expect(abs(anchor.stiffness - 676.0 * mass) <= 1e-12 * anchor.stiffness && abs(anchor.damping - 46.8 * mass) <= 1e-12 * anchor.damping
               && anchor.forceCap == 2.0 && anchor.dampingCap == 2.0, "coefficients: k \(anchor.stiffness) c \(anchor.damping) F \(anchor.forceCap)")
    let heavy = HandAnchor.defaultCoefficients(mass: 0.5, gravity: gStandard)
    try expect(heavy.cap == 0.5 * gStandard && HandAnchor.defaultCoefficients(mass: 0.1, gravity: gStandard).cap == 2.0, "cap = max(2 N, M g): \(heavy.cap)")
    // Weights: arc-length Gaussian from vertex 0 on the ring, sigma = 0.3 sqrt(A/pi) of the current net area.
    let sigma = 0.3 * (Geometry.netArea(positions: x0[1], rings: b.reference.rings) / Double.pi).squareRoot()
    let edge = (x0[1][1] - x0[1][0]).length
    let w0 = anchor.weights[anchor.particles.firstIndex(of: 0)!]
    for k in [1, 2, 23, 22] {
        let arc = Double(min(k, 24 - k)) * edge
        let ratio = anchor.weights[anchor.particles.firstIndex(of: k)!] / w0
        try expect(abs(ratio - exp(-arc * arc / (2.0 * sigma * sigma))) <= 1e-10, "weight ratio of vertex \(k): \(ratio)")
    }
    try expect(abs(anchor.weights.reduce(0.0, +) - 1.0) <= 1e-14 && anchor.particles.contains(1), "weights normalized, fixed particle in the support")
    let a0 = anchor.anchor(positions: x0[1])
    let springKink = anchor.forceCap / anchor.stiffness
    let h = frameDt / 2.0
    let dampingStiffness = anchor.damping / h
    let dampingKink = anchor.dampingCap / dampingStiffness
    let nS = Vec2(x: cos(0.3), y: sin(0.3))
    let nD = Vec2(x: cos(1.9), y: sin(1.9))
    func assembled(_ world: World, _ positions: [Vec2]) -> GlobalEnergySystem {
        world.assemble(layout: layout, positions: positions, substepStart: x0, inertialTarget: x0, h: h).system
    }
    var report: [String] = []
    var maxGradientError = 0.0
    // (spring r / r_c, damping r_d / r_c,d, hold-mode target move)
    let cases: [(Double, Double, Vec2)] = [(0.5, 0.5, .zero), (3.0, 3.0, .zero), (0.5, 3.0, .zero), (3.0, 0.5, .zero), (0.7, 0.4, Vec2(x: 1e-3, y: -2e-3))]
    for (sS, sD, move) in cases {
        // Body 1 translated by T: a(x) - a(x0) = T; the damping target is a(x0) + move, so r_d = |T - move|.
        let translation = move + nD * (sD * dampingKink)
        var positions = base.islandPositions(layout: layout, bodyPositions: x0)
        for i in 0..<layout.particleCounts[1] { positions[layout.particleOffsets[1] + i] += translation }
        let target = a0 + translation - nS * (sS * springKink)
        anchor.target = target - move
        var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: move != .zero))
        world.beginHand(.grab, anchor, body: 1)
        if move != .zero { world.moveHand(.grab, to: target, body: 1) }
        var trial = world
        trial.prepareHandPiece(from: 0.0, to: h, x0: x0, h: h)
        let with = assembled(trial, positions)
        let without = assembled(base, positions)
        let local = Array(positions[layout.particleOffsets[1]..<(layout.particleOffsets[1] + layout.particleCounts[1])])
        let aX = anchor.anchor(positions: local)
        let expectedEnergy = Huber.value((aX - target).length, stiffness: anchor.stiffness, cap: anchor.forceCap)
            + Huber.value((aX - (a0 + move)).length, stiffness: dampingStiffness, cap: anchor.dampingCap)
        let added = with.energy - without.energy
        try expect(abs(added - expectedEnergy) <= 1e-9 * max(abs(expectedEnergy), 1e-12), "case \(sS),\(sD): energy added \(added) vs closed form \(expectedEnergy)")
        let rowsAdded = with.lowRankRows.count - without.lowRankRows.count
        try expect(rowsAdded == (sS < 1.0 ? 2 : 1) + (sD < 1.0 ? 2 : 1) && with.lowRankRows.allSatisfy { $0.secondDerivative > 0.0 }, "case \(sS),\(sD): rows \(rowsAdded)")
        let gradient = zip(with.gradient, without.gradient).map { $0 - $1 }
        var error = 0.0
        var scale = 0.0
        for particle in layout.particleOffsets[1]..<(layout.particleOffsets[1] + layout.particleCounts[1]) {
            let dof = layout.dofByParticle[particle]
            guard dof >= 0 else { continue }
            for axis in 0..<2 {
                let step = 1e-7
                var plus = positions, minus = positions
                if axis == 0 { plus[particle].x += step; minus[particle].x -= step } else { plus[particle].y += step; minus[particle].y -= step }
                let fd = ((assembled(trial, plus).energy - assembled(base, plus).energy) - (assembled(trial, minus).energy - assembled(base, minus).energy)) / (2.0 * step)
                error = max(error, abs(fd - gradient[dof + axis]))
                scale = max(scale, abs(gradient[dof + axis]))
            }
        }
        maxGradientError = max(maxGradientError, error / scale)
        try expect(error <= 1e-6 * scale, "case \(sS),\(sD): gradient FD error \(error) of \(scale)")
        let fixedDOF = layout.dofByParticle[layout.particleOffsets[1] + 1]
        try expect(fixedDOF < 0, "fixed particle has no DOF")
        report.append("(\(sS),\(sD)\(move != .zero ? ",move" : "")) E=\(added) rows=\(rowsAdded) fdRel=\(error / scale)")
    }
    // C1 at the kinks: gradients at r_c (1 +- 1e-12) of the spring and of the damping differ by <= 1e-9 relative.
    var jumps: [Double] = []
    for kinked in 0..<2 {
        var sides: [[Double]] = []
        for factor in [1.0 - 1e-12, 1.0 + 1e-12] {
            let sS = kinked == 0 ? factor : 0.5
            let sD = kinked == 1 ? factor : 0.5
            let translation = nD * (sD * dampingKink)
            var positions = base.islandPositions(layout: layout, bodyPositions: x0)
            for i in 0..<layout.particleCounts[1] { positions[layout.particleOffsets[1] + i] += translation }
            anchor.target = a0 + translation - nS * (sS * springKink)
            var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270))
            world.beginHand(.grab, anchor, body: 1)
            var trial = world
            trial.prepareHandPiece(from: 0.0, to: h, x0: x0, h: h)
            sides.append(zip(assembled(trial, positions).gradient, assembled(base, positions).gradient).map { $0 - $1 })
        }
        let jump = zip(sides[0], sides[1]).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / sides[1].reduce(0.0) { max($0, abs($1)) }
        jumps.append(jump)
        try expect(jump <= 1e-9, "\(kinked == 0 ? "spring" : "damping") kink: gradient jump \(jump)")
    }
    // Heavy body through both constructors (M = 25 x 20 g = 0.5 kg, M g = 4.905 N above the 2 N floor): F = F_d = M g, and
    // in a hold-mode World the spring reading saturates at M g (target 3 r_c away) and the damping reading saturates at M g
    // on the next frame (a 0.2 m target jump, far beyond the damping kink F_d h / c).
    var heavyReport: [String] = []
    let heavyBody = try fanKernel(boundary: circle(center: .zero, radius: 0.02, count: 24), center: .zero, mu: 60.0, mass: 2e-2, tau: 0.04)
    let heavyMass = 25.0 * 2e-2
    for kind in HandKind.allCases {
        var heavy = kind == .grab ? HandAnchor.grab(kernel: heavyBody, point: heavyBody.state.positions[0], gravity: gStandard) : HandAnchor.move(kernel: heavyBody, gravity: gStandard)
        let cap = heavyMass * gStandard
        try expect(abs(heavy.forceCap - cap) <= 1e-12 * cap && abs(heavy.dampingCap - cap) <= 1e-12 * cap
                   && abs(heavy.stiffness - 676.0 * heavyMass) <= 1e-12 * heavy.stiffness && abs(heavy.damping - 46.8 * heavyMass) <= 1e-12 * heavy.damping,
                   "heavy \(kind): F \(heavy.forceCap) F_d \(heavy.dampingCap) vs M g \(cap)")
        heavy.target = heavy.anchor(positions: heavyBody.state.positions) + Vec2(x: 3.0 * heavy.forceCap / heavy.stiffness, y: 0.0)
        var world = try World(bodies: [heavyBody], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: true))
        world.beginHand(kind, heavy, body: 0)
        let first = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        world.moveHand(kind, to: heavy.target + Vec2(x: 0.0, y: 0.2), body: 0)
        let second = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(first.stopReason.isSuccess && second.stopReason.isSuccess, "heavy \(kind): \(first.stopReason) \(second.stopReason)")
        let springs = (first.segments + second.segments).map { $0.handReadings[0].spring.length }
        let dampings = (first.segments + second.segments).map { $0.handReadings[0].damping.length }
        try expect(springs.allSatisfy { abs($0 - cap) <= 1e-12 * cap }, "heavy \(kind): spring readings \(springs) must saturate at M g \(cap)")
        try expect(dampings.allSatisfy { $0 <= cap * (1.0 + 1e-12) } && abs(dampings[2] - cap) <= 1e-12 * cap, "heavy \(kind): damping readings \(dampings), jump piece must saturate at M g \(cap)")
        heavyReport.append("\(kind)(F=\(heavy.forceCap) spring=\(springs.max()!) jumpDamping=\(dampings[2]))")
    }
    print("G1 k=\(anchor.stiffness) c=\(anchor.damping) F=\(anchor.forceCap) support=\(anchor.particles.count) sigma=\(sigma) " + report.joined(separator: " ") + " maxFDRel=\(maxGradientError) kinkJumps(spring,damping)=\(jumps) heavy: " + heavyReport.joined(separator: " "))
}

/// Disc grabbed at vertex 0 (target at the anchor), zero gravity and drag; the target runs on a circle of radius 50 mm at
/// 0.3 m/s starting at the anchor, commanded at every frame start. `release` ends the grab before that frame.
private func arcRun(frames: Int, substeps: Int = 2, release: Int? = nil, record: (Int, World, WorldStepResult) throws -> Void) throws -> World {
    let body = try handDisc()
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let anchor = handGrabAt(body, vertex: 0)
    world.beginHand(.grab, anchor, body: 0)
    let radius = 0.05, speed = 0.3
    let center = anchor.target - Vec2(x: radius, y: 0.0)
    for frame in 1...frames {
        if frame == release { world.endHand(.grab, body: 0) }
        if release.map({ frame < $0 }) ?? true {
            let angle = speed / radius * frameDt * Double(frame)
            world.moveHand(.grab, to: center + Vec2(x: cos(angle), y: sin(angle)) * radius, body: 0)
        }
        let step = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(step.stopReason.isSuccess && step.splits == 0, "arc frame \(frame): \(step.stopReason) splits \(step.splits)")
        try record(frame, world, step)
    }
    return world
}

private func testG2HandImpulse() throws {
    // Momentum: every piece changes the total momentum by h * F_hand(x1) (spring plus damping reading), zero gravity and drag.
    var momentum = Vec2.zero
    var worst = 0.0
    var pieces = 0
    var dampingSeen = 0.0
    var springSeen = 0.0
    _ = try arcRun(frames: 60) { frame, _, step in
        for segment in step.segments {
            try expect(segment.handReadings.count == 1, "frame \(frame): one hand reading")
            let reading = segment.handReadings[0]
            let impulse = reading.total * segment.h
            let change = segment.linearMomentum - momentum
            let error = (change - impulse).length / max(impulse.length, 1e-15)
            worst = max(worst, error)
            try expect((change - impulse).length <= 1e-9 * impulse.length + 1e-18, "frame \(frame): momentum change \(change) vs h F_hand \(impulse) (relative \(error))")
            momentum = segment.linearMomentum
            dampingSeen = max(dampingSeen, reading.damping.length)
            springSeen = max(springSeen, reading.spring.length)
            pieces += 1
        }
    }
    try expect(dampingSeen > 1e-3 && springSeen > 1e-3, "both force parts act: spring \(springSeen) damping \(dampingSeen)")
    print("G2 pieces=\(pieces) maxRelative=\(worst) maxSpring=\(springSeen)N maxDamping=\(dampingSeen)N finalMomentum=(\(momentum.x),\(momentum.y))")
}

private func testG3ReleaseContinuity() throws {
    // Release at frame 30: the release piece conserves momentum (no hand force) and differs from the same piece still
    // grabbed by exactly h F_hand in momentum; per vertex, positions and velocities after the piece differ from the kept
    // piece within the implicit Euler bounds h^2 ||f||_{M^-1} and h ||f||_{M^-1} (mass norm).
    var kept: World?
    var released: World?
    var keptStep: WorldStepResult?
    var releasedStep: WorldStepResult?
    var before = Vec2.zero
    var energyBefore = 0.0
    _ = try arcRun(frames: 29) { frame, world, step in
        if frame == 29 { kept = world; released = world; before = step.segments.last!.linearMomentum }
    }
    guard var kept, var released else { throw TestFailure.assertion("no state at frame 29") }
    var keptPiece = kept, releasedPiece = released
    let x0 = kept.bodies[0].kernel.state.positions
    energyBefore = kept.hands.anchors[0][0]!.energy(positions: x0)
    let radius = 0.05, speed = 0.3
    let anchor0 = handGrabAt(try handDisc(), vertex: 0)
    let center = anchor0.target - Vec2(x: radius, y: 0.0)
    let angle = speed / radius * frameDt * 30.0
    kept.moveHand(.grab, to: center + Vec2(x: cos(angle), y: sin(angle)) * radius, body: 0)
    released.endHand(.grab, body: 0)
    keptStep = kept.step(dt: frameDt, substeps: 2, gravity: .zero)
    releasedStep = released.step(dt: frameDt, substeps: 2, gravity: .zero)
    guard let keptStep, let releasedStep, keptStep.stopReason.isSuccess, releasedStep.stopReason.isSuccess else { throw TestFailure.assertion("frame 30 failed") }
    let r = releasedStep.segments[0]
    let k = keptStep.segments[0]
    let conserved = (r.linearMomentum - before).length
    try expect(conserved <= 1e-12 * before.length, "released piece conserves momentum: change \(conserved) of \(before.length)")
    let difference = k.linearMomentum - r.linearMomentum
    let impulse = k.handReadings[0].total * k.h
    try expect((difference - impulse).length <= 1e-9 * impulse.length, "kept minus released momentum \(difference) vs h F_hand \(impulse)")
    try expect(abs(r.handWork + energyBefore) <= 1e-12 * energyBefore && r.handReadings.isEmpty && r.handDissipation == 0.0 && releasedStep.segments[1].handWork == 0.0,
               "release books -E_grab(x0): \(r.handWork) vs \(-energyBefore)")
    // Per-vertex continuity (design G3): the release piece alone, as a half-frame step from the same x0, v0 (the kept world
    // commanded to the chord midpoint, which is the first-piece target of the two-substep frame). Subtracting the two
    // implicit Euler equations, M (x_k - x_r) / h^2 + (grad Phi(x_k) - grad Phi(x_r)) = f_k with f_k,i = w_i F_hand(x_k);
    // where the rest of the energy is convex along the segment this gives ||x_k - x_r||_M <= h^2 ||f_k||_{M^-1} and, with
    // v = (x - x0) / h, ||v_k - v_r||_M <= h ||f_k||_{M^-1}.
    let target29 = center + Vec2(x: cos(speed / radius * frameDt * 29.0), y: sin(speed / radius * frameDt * 29.0)) * radius
    let target30 = center + Vec2(x: cos(angle), y: sin(angle)) * radius
    keptPiece.moveHand(.grab, to: (target29 + target30) * 0.5, body: 0)
    releasedPiece.endHand(.grab, body: 0)
    let keptHalf = keptPiece.step(dt: frameDt / 2.0, substeps: 1, gravity: .zero)
    let releasedHalf = releasedPiece.step(dt: frameDt / 2.0, substeps: 1, gravity: .zero)
    try expect(keptHalf.stopReason.isSuccess && releasedHalf.stopReason.isSuccess && keptHalf.segments.count == 1 && releasedHalf.segments.count == 1, "half-frame release pieces failed")
    let halfImpulse = keptHalf.segments[0].linearMomentum - releasedHalf.segments[0].linearMomentum
    try expect((halfImpulse - difference).length <= 1e-9 * difference.length, "half-frame piece must equal the first piece: \(halfImpulse) vs \(difference)")
    let hPiece = keptHalf.segments[0].h
    let keptState = keptPiece.bodies[0].kernel.state, releasedState = releasedPiece.bodies[0].kernel.state
    let masses = keptState.inverseMasses.map { 1.0 / $0 }
    let handForce = keptHalf.segments[0].handReadings[0].total
    let grabbed = keptPiece.hands.anchors[0][0]!
    let forceNorm = zip(grabbed.particles, grabbed.weights).reduce(0.0) { $0 + ($1.1 * handForce).lengthSquared / masses[$1.0] }.squareRoot()
    func massNorm(_ a: [Vec2], _ b: [Vec2]) -> Double { zip(zip(a, b), masses).reduce(0.0) { $0 + $1.1 * ($1.0.0 - $1.0.1).lengthSquared }.squareRoot() }
    let positionDifference = massNorm(keptState.positions, releasedState.positions)
    let velocityDifference = massNorm(keptState.velocities, releasedState.velocities)
    let positionBound = hPiece * hPiece * forceNorm, velocityBound = hPiece * forceNorm
    let vertexPosition = zip(keptState.positions, releasedState.positions).reduce(0.0) { max($0, ($1.0 - $1.1).length) }
    let vertexVelocity = zip(keptState.velocities, releasedState.velocities).reduce(0.0) { max($0, ($1.0 - $1.1).length) }
    try expect(positionDifference <= positionBound && velocityDifference <= velocityBound,
               "per-vertex release continuity: ||dx||_M \(positionDifference) (bound \(positionBound)), ||dv||_M \(velocityDifference) (bound \(velocityBound))")
    print("G3 releaseMomentumChange=\(conserved) keptMinusReleased=(\(difference.x),\(difference.y)) hF=(\(impulse.x),\(impulse.y)) releaseWork=\(r.handWork) | piece: ||dx||_M=\(positionDifference) bound=\(positionBound) ||dv||_M=\(velocityDifference) bound=\(velocityBound) maxVertex|dx|=\(vertexPosition) maxVertex|dv|=\(vertexVelocity)")
}

private func testG4ForceCap() throws {
    // Round normal (standard inertial mass) grabbed at its rightmost vertex, zero gravity, static wall 5 mm to its right;
    // target 50 mm inside the wall (design B.4) and 150 mm inside: every reading has |spring| <= F, |damping| <= F_d and
    // |total| <= F + F_d, no crossing, strictly positive gap. The round's kink r_c = F/k = 2 N/(26^2 x 0.0306 kg) = 97 mm
    // exceeds 50 mm, so only the 150 mm target saturates the spring at F.
    let asset = try loadAsset("round")
    let body = try assetKernel(asset, totalMass: 0.030649830209967463)
    let outer = asset.rings[0].indices
    let vertex = outer.max { body.state.positions[$0].x < body.state.positions[$1].x }!
    let face = body.state.positions[vertex].x + 5e-3
    let wall = KinematicPolyline(vertices: [Vec2(x: face, y: -0.3), Vec2(x: face + 0.3, y: -0.3), Vec2(x: face + 0.3, y: 0.3), Vec2(x: face, y: 0.3)])
    var report: [String] = []
    for depth in [0.05, 0.15] {
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
        var anchor = HandAnchor.grab(kernel: body, point: body.state.positions[vertex], gravity: gStandard)
        anchor.target = Vec2(x: face + depth, y: body.state.positions[vertex].y)
        world.beginHand(.grab, anchor, body: 0)
        var maxSpring = 0.0, maxDamping = 0.0, maxTotal = 0.0, minGap = Double.infinity, crossings = 0
        var lastSpring = 0.0
        for frame in 1...40 {
            let step = world.step(dt: frameDt, substeps: 2, gravity: .zero)
            try expect(step.stopReason.isSuccess, "depth \(depth) frame \(frame): \(step.stopReason)")
            for segment in step.segments {
                let reading = segment.handReadings[0]
                maxSpring = max(maxSpring, reading.spring.length)
                maxDamping = max(maxDamping, reading.damping.length)
                maxTotal = max(maxTotal, reading.total.length)
                minGap = min(minGap, segment.minimumExternalGap ?? .infinity)
                lastSpring = reading.spring.length
            }
            crossings = max(crossings, ProbeGeometry.trueCrossings(world.bodies[0].kernel.state.positions, loops: asset.rings).count)
        }
        try expect(maxSpring <= anchor.forceCap * (1.0 + 1e-12) && maxDamping <= anchor.dampingCap * (1.0 + 1e-12) && maxTotal <= anchor.forceCap + anchor.dampingCap + 1e-9,
                   "depth \(depth) caps: spring \(maxSpring) damping \(maxDamping) total \(maxTotal)")
        if depth > anchor.forceCap / anchor.stiffness {
            try expect(abs(lastSpring - anchor.forceCap) <= 1e-12 * anchor.forceCap, "depth \(depth): spring saturates at F: \(lastSpring)")
        }
        try expect(minGap > 0.0 && crossings == 0, "depth \(depth): gap \(minGap) crossings \(crossings)")
        report.append("depth=\(depth) maxSpring=\(maxSpring) maxDamping=\(maxDamping) maxTotal=\(maxTotal) finalSpring=\(lastSpring) minExternalGap=\(minGap) crossings=\(crossings)")
    }
    let anchor = HandAnchor.grab(kernel: body, point: body.state.positions[vertex], gravity: gStandard)
    print("G4 F=\(anchor.forceCap) k=\(anchor.stiffness) r_c=\(anchor.forceCap / anchor.stiffness) " + report.joined(separator: " | "))
}

private func testG5RelativeDamping() throws {
    // Target at 0.5 m/s from the anchor, zero gravity and drag: relative damping does no work in uniform motion, so the
    // steady anchor lag is below 1e-6 m (absolute damping would hold it at 2 zeta v / omega = 34.6 mm). The disc is pulled
    // radially at vertex 0: a rotation about the anchor is a free mode (no gravity, no drag), and an off-axis pull would
    // set the disc spinning about the anchor, whose centripetal force is a lag of its own.
    let body = try handDisc()
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let anchor = handGrabAt(body, vertex: 0)
    world.beginHand(.grab, anchor, body: 0)
    let velocity = Vec2(x: 0.5, y: 0.0)
    var lags: [Double] = []
    for frame in 1...120 {
        let target = anchor.target + velocity * (frameDt * Double(frame))
        world.moveHand(.grab, to: target, body: 0)
        let step = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(step.stopReason.isSuccess, "frame \(frame): \(step.stopReason)")
        if frame % 30 == 0 { lags.append((world.hands.anchors[0][0]!.anchor(positions: world.bodies[0].kernel.state.positions) - target).length) }
    }
    try expect(lags.last! < 1e-6, "steady lag \(lags.last!) m")
    print("G5 lag(0.25,0.5,0.75,1.0 s)=\(lags)")
}

private func testG6MoveField() throws {
    // E_move on notes normal, zero drag and gravity: the moved state equals the free state plus a uniform translation (the
    // term is a uniform acceleration field), residual below 1e-6 m; and a press without motion pulls nothing.
    let asset = try loadAsset("notes")
    let body = try assetKernel(asset)
    var free = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    var moved = free
    let anchor = HandAnchor.move(kernel: body, gravity: gStandard)
    moved.beginHand(.move, anchor, body: 0)
    for frame in 1...20 {
        moved.moveHand(.move, to: anchor.target + Vec2(x: 0.2 * frameDt * Double(frame), y: 0.05 * frameDt * Double(frame)), body: 0)
        let a = free.step(dt: frameDt, substeps: 2, gravity: .zero)
        let b = moved.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(a.stopReason.isSuccess && b.stopReason.isSuccess, "frame \(frame): \(a.stopReason) \(b.stopReason)")
    }
    let p = free.bodies[0].kernel.state, q = moved.bodies[0].kernel.state
    let masses = p.inverseMasses.map { 1.0 / $0 }
    let total = masses.reduce(0.0, +)
    let mean = zip(zip(q.positions, p.positions), masses).reduce(Vec2.zero) { $0 + ($1.0.0 - $1.0.1) * $1.1 } / total
    let residual = zip(q.positions, p.positions).reduce(0.0) { max($0, (($1.0 - $1.1) - mean).length) }
    try expect(mean.length > 1e-3 && residual < 1e-6, "translation \(mean.length) residual \(residual)")
    // Press (design B.2): the move target starts at the mass-weighted centroid. Notes has non-uniform particle masses, so a
    // target at any other point (the plain mean, say) would pull at press; without cursor motion beginHand(.move) gives
    // E_move(x0) = 0, zero switch energy and zero hand readings (the centroid does not move without external force).
    let particleMasses = body.state.inverseMasses.filter { $0 > 0.0 }.map { 1.0 / $0 }
    let centroid = massCentroid(body.state).centroid
    try expect(particleMasses.max()! >= 1.05 * particleMasses.min()!, "notes masses must be non-uniform: \(particleMasses.min()!)-\(particleMasses.max()!)")
    try expect((anchor.target - centroid).length <= 1e-12 && anchor.energy(positions: body.state.positions) <= 1e-24, "press target \(anchor.target) vs centroid \(centroid)")
    var pressed = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    pressed.beginHand(.move, anchor, body: 0)
    var pressWork = 0.0, pressForce = 0.0
    for frame in 1...2 {
        let step = pressed.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(step.stopReason.isSuccess, "press frame \(frame): \(step.stopReason)")
        for segment in step.segments {
            pressWork = max(pressWork, abs(segment.handWork))
            pressForce = max(pressForce, segment.handReadings[0].total.length)
        }
    }
    try expect(pressWork <= 1e-18 && pressForce <= 1e-9, "press without motion: |hand work| \(pressWork) J, |F_hand| \(pressForce) N")
    print("G6 particles=\(masses.count) translation=(\(mean.x),\(mean.y)) deRigidResidual=\(residual) | press: massRange=\(particleMasses.min()!)-\(particleMasses.max()!) maxHandWork=\(pressWork) maxHandForce=\(pressForce)")
}

private func testG7HandSplitConsistency() throws {
    // One frame with a 3 mm target move of the grab: ramp end states of 1, 2, 4, 8 pieces converge to the 64-piece ramp
    // state at first order (ratios 1.6-2.4); the zero-order hold does not (all ratios < 1.3).
    func distance(_ a: [Vec2], _ b: [Vec2]) -> Double { sqrt(zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1).lengthSquared }) }
    func series(hold: Bool) throws -> [Int: [Vec2]] {
        var result: [Int: [Vec2]] = [:]
        for k in [1, 2, 4, 8, 64] {
            let body = try handDisc()
            var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: hold))
            let anchor = handGrabAt(body, vertex: 0)
            world.beginHand(.grab, anchor, body: 0)
            world.moveHand(.grab, to: anchor.target + Vec2(x: 3e-3, y: 0.0), body: 0)
            let step = world.step(dt: frameDt, substeps: k, gravity: .zero)
            try expect(step.stopReason.isSuccess && step.splits == 0, "k=\(k) hold=\(hold): \(step.stopReason)")
            result[k] = world.bodies[0].kernel.state.positions
        }
        return result
    }
    let ramp = try series(hold: false)
    let hold = try series(hold: true)
    let reference = ramp[64]!
    let rampErrors = [1, 2, 4, 8].map { distance(ramp[$0]!, reference) }
    let holdErrors = [1, 2, 4, 8].map { distance(hold[$0]!, reference) }
    let rampRatios = zip(rampErrors, rampErrors.dropFirst()).map { $0 / $1 }
    let holdRatios = zip(holdErrors, holdErrors.dropFirst()).map { $0 / $1 }
    try expect(rampRatios.allSatisfy { $0 >= 1.6 && $0 <= 2.4 }, "ramp must converge at first order: errors \(rampErrors) ratios \(rampRatios)")
    // The zero-order hold (R-P3-0b, RB4) must fail the ramp criterion and stay O(frame) away at k = 8. Its ratios are not
    // monotone here (the damping of the whole jump on the first piece is capped at F_d), so the W41 band < 1.3 is not used.
    try expect(!holdRatios.allSatisfy { $0 >= 1.6 && $0 <= 2.4 } && holdErrors[3] >= 3.0 * rampErrors[3],
               "hold must not pass the ramp criterion: errors \(holdErrors) ratios \(holdRatios)")
    print("G7 rampErrors=\(rampErrors) rampRatios=\(rampRatios) holdErrors=\(holdErrors) holdRatios=\(holdRatios) displacement64=\(distance(reference, try handDisc().state.positions))")
}

/// Ledger of a single-body hand run: Delta KE + Delta Pi + drag + material + hand dissipation - (gas + hand work).
private func handLedgerRun(_ world: inout World, frames: Int, substeps: Int, command: (inout World, Int) -> Void, check: (WorldSegmentDiagnostic) throws -> Void = { _ in }) throws -> (residual: Double, input: Double, scale: Double, balance: Double) {
    let masses = world.bodies[0].kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }
    func kinetic(_ world: World) -> Double { zip(world.bodies[0].kernel.state.velocities, masses).reduce(0.0) { $0 + 0.5 * $1.1 * $1.0.lengthSquared } }
    let kinetic0 = kinetic(world)
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var dissipation = 0.0, input = 0.0, scale = 0.0
    for frame in 1...frames {
        command(&world, frame)
        let step = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(step.stopReason.isSuccess, "hand ledger substeps \(substeps) frame \(frame): \(step.stopReason)")
        for segment in step.segments {
            try check(segment)
            dissipation += segment.dragDissipation + segment.materialDissipation + segment.handDissipation
            input += segment.gasInputWork + segment.handWork
            scale += abs(segment.gasInputWork) + abs(segment.handWork)
        }
    }
    let balance = kinetic(world) - kinetic0 + (world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0) + dissipation
    return (balance - input, input, scale, balance)
}

private func testG8HandLedger() throws {
    // (i) Closed forms per piece: a new grab books E(x0; g), a target move F_hand(x1).(g1 - g0), a pin -E(x0), an unpin
    // +E(x0), a release -E(x0); the dissipation is -F_damp.(a(x1) - a(x0) - (g1 - g0)) >= 0. (ii) Over an event sequence
    // with grab and move, drag and tau, the residual converges at first order and closes only with the hand work. (iii)
    // An event and a move in the same frame. (iv) Switch energies beyond the kink against F (r - r_c / 2).
    let body = try handDisc(airDrag: 1e-2)
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    var anchor = handGrabAt(body, vertex: 3)
    anchor.target += Vec2(x: 2e-3, y: 1e-3)
    var x0 = world.bodies[0].kernel.state.positions
    world.beginHand(.grab, anchor, body: 0)
    var step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let created = anchor.energy(positions: x0)
    try expect(abs(step.segments[0].handWork - (created + Vec2.dot(step.segments[0].handReadings[0].total, .zero))) <= 1e-12 * created, "new grab: \(step.segments[0].handWork) vs \(created)")
    // The committed World stores E_grab and never D_hand: stored energy minus that of the same state without hands.
    let x1 = world.bodies[0].kernel.state.positions
    let storedHand = world.storedEnergy(positions: [x1]) - (try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))).storedEnergy(positions: [x1])
    try expect(abs(storedHand - anchor.energy(positions: x1)) <= 1e-9 * anchor.energy(positions: x1), "stored hand energy \(storedHand) vs E_grab(x1) \(anchor.energy(positions: x1))")
    var closedForm: [String] = ["create=\(created) storedHand=\(storedHand)"]
    var target = anchor.target
    for n in 1...3 {
        x0 = world.bodies[0].kernel.state.positions
        let previous = target
        target += Vec2(x: 1.5e-3, y: -0.5e-3 * Double(n))
        world.moveHand(.grab, to: target, body: 0)
        step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        let segment = step.segments[0]
        let reading = segment.handReadings[0]
        let expected = Vec2.dot(reading.total, target - previous)
        let a0 = anchor.anchor(positions: x0)
        let dissipation = -Vec2.dot(reading.damping, reading.anchor - a0 - (target - previous))
        try expect(abs(segment.handWork - expected) <= 1e-12 * abs(expected), "move \(n): \(segment.handWork) vs \(expected)")
        try expect(abs(segment.handDissipation - dissipation) <= 1e-12 * abs(dissipation) && dissipation > 0.0, "move \(n): dissipation \(segment.handDissipation) vs \(dissipation)")
        closedForm.append("move\(n)=\(expected)/diss=\(dissipation)")
    }
    for (label, action) in [("pin", 0), ("unpin", 1), ("release", 2)] {
        x0 = world.bodies[0].kernel.state.positions
        var held = anchor
        held.target = target
        let energy = held.energy(positions: x0)
        switch action {
        case 0: world.setPinned(true, body: 0)
        case 1: world.setPinned(false, body: 0)
        default: world.endHand(.grab, body: 0)
        }
        step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        let expected = action == 1 ? energy : -energy
        try expect(abs(step.segments[0].handWork - expected) <= 1e-12 * energy, "\(label): \(step.segments[0].handWork) vs \(expected)")
        closedForm.append("\(label)=\(expected)")
    }
    // (iii) An event and a target move before the same step: the piece books E(x0; gs) - E(x0; g0) + F_hand(x1).(g1 - gs),
    // gs the target the event left (not the committed one): a new grab, a regrab of a held body and an unpin, each followed
    // by a move command in the same frame (the first frame of every dynamics run is the first case).
    do {
        var events = try World(bodies: [try handDisc()], configuration: WorldConfiguration(boundaryDrag: .decision270))
        func piece(_ label: String, switched: Double, start: Vec2, end: Vec2) throws {
            let x0 = events.bodies[0].kernel.state.positions
            events.moveHand(.grab, to: end, body: 0)
            let segment = events.step(dt: frameDt, substeps: 1, gravity: .zero).segments[0]
            let reading = segment.handReadings[0]
            let expected = switched + Vec2.dot(reading.total, end - start)
            let a0 = events.hands.anchors[0][0]!.anchor(positions: x0)
            let dissipation = -Vec2.dot(reading.damping, reading.anchor - a0 - (end - start))
            try expect(abs(Vec2.dot(reading.total, end - start)) >= 0.1 * abs(switched), "\(label): the move term must be visible")
            try expect(abs(segment.handWork - expected) <= 1e-12 * abs(expected), "\(label): hand work \(segment.handWork) vs E(x0;gs) - E(x0;g0) + F.(g1 - gs) \(expected)")
            try expect(abs(segment.handDissipation - dissipation) <= 1e-12 * abs(dissipation) && dissipation > 0.0, "\(label): dissipation \(segment.handDissipation) vs \(dissipation)")
            closedForm.append("\(label)=\(expected)")
        }
        let kernel0 = events.bodies[0].kernel
        var first = handGrabAt(kernel0, vertex: 5)
        first.target += Vec2(x: 1e-3, y: 0.0)
        events.beginHand(.grab, first, body: 0)
        let g1 = first.target + Vec2(x: 2e-3, y: 1e-3)
        try piece("beginMove", switched: first.energy(positions: kernel0.state.positions), start: first.target, end: g1)
        var held = first
        held.target = g1
        let x0 = events.bodies[0].kernel.state.positions
        var second = handGrabAt(events.bodies[0].kernel, vertex: 14)
        second.target += Vec2(x: -1e-3, y: 0.0)
        events.beginHand(.grab, second, body: 0)
        try piece("regrabMove", switched: second.energy(positions: x0) - held.energy(positions: x0), start: second.target, end: second.target + Vec2(x: 1e-3, y: 2e-3))
        events.setPinned(true, body: 0)
        let pinnedTarget = events.hands.anchors[0][0]!.target + Vec2(x: 1e-3, y: 0.0)
        events.moveHand(.grab, to: pinnedTarget, body: 0)
        let pinnedStep = events.step(dt: frameDt, substeps: 1, gravity: .zero)
        try expect(pinnedStep.stopReason.isSuccess && pinnedStep.segments[0].handReadings.isEmpty && (events.hands.anchors[0][0]!.target - pinnedTarget).length <= 1e-15, "pinned frame")
        events.setPinned(false, body: 0)
        let unpinned = events.hands.anchors[0][0]!
        try piece("unpinMove", switched: unpinned.energy(positions: events.bodies[0].kernel.state.positions), start: unpinned.target, end: unpinned.target + Vec2(x: 0.0, y: 1.5e-3))
    }
    // (iv) Switch energies beyond the kink r_c = F/k (59 mm for the disc) against the closed form F (r - r_c / 2), and the
    // in-zone creation of (i) against k r^2 / 2, independently of HandAnchor.energy and Huber.value.
    do {
        let rInZone = (anchor.anchor(positions: body.state.positions) - anchor.target).length
        try expect(abs(created - 0.5 * anchor.stiffness * rInZone * rInZone) <= 1e-12 * created, "in-zone creation \(created) vs k r^2 / 2")
        let far = try handDisc()
        var outside = try World(bodies: [far], configuration: WorldConfiguration(boundaryDrag: .decision270))
        var grab = handGrabAt(far, vertex: 7)
        let kink = grab.forceCap / grab.stiffness
        grab.target += Vec2(x: cos(0.7), y: sin(0.7)) * (1.7 * kink)
        func closed(_ r: Double) -> Double { grab.forceCap * (r - 0.5 * kink) }
        let r0 = (grab.anchor(positions: far.state.positions) - grab.target).length
        outside.beginHand(.grab, grab, body: 0)
        let begin = outside.step(dt: frameDt, substeps: 1, gravity: .zero)
        try expect(begin.stopReason.isSuccess && abs(begin.segments[0].handWork - closed(r0)) <= 1e-12 * closed(r0), "create beyond the kink: \(begin.segments[0].handWork) vs F (r - r_c/2) \(closed(r0))")
        let r1 = (grab.anchor(positions: outside.bodies[0].kernel.state.positions) - grab.target).length
        outside.endHand(.grab, body: 0)
        let end = outside.step(dt: frameDt, substeps: 1, gravity: .zero)
        try expect(r1 > kink && end.stopReason.isSuccess && abs(end.segments[0].handWork + closed(r1)) <= 1e-12 * closed(r1), "release beyond the kink (r \(r1), r_c \(kink)): \(end.segments[0].handWork) vs -F (r - r_c/2) \(-closed(r1))")
        closedForm.append("createFar(r=\(r0))=\(closed(r0)) releaseFar(r=\(r1))=\(-closed(r1))")
    }
    func eventRun(substeps: Int) throws -> (residual: Double, input: Double, scale: Double, balance: Double) {
        var events = try World(bodies: [try handDisc(airDrag: 1e-2)], configuration: WorldConfiguration(boundaryDrag: .decision270))
        var grabTarget = Vec2.zero, moveTarget = Vec2.zero
        return try handLedgerRun(&events, frames: 16, substeps: substeps, command: { world, frame in
            let kernel = world.bodies[0].kernel
            switch frame {
            case 2:
                var grab = handGrabAt(kernel, vertex: 0)
                grab.target += Vec2(x: 1e-3, y: 0.0)
                grabTarget = grab.target
                world.beginHand(.grab, grab, body: 0)
            case 3, 4, 5, 11:
                grabTarget += Vec2(x: 1e-3, y: 5e-4)
                world.moveHand(.grab, to: grabTarget, body: 0)
            case 6:
                let move = HandAnchor.move(kernel: kernel, gravity: gStandard)
                moveTarget = move.target
                world.beginHand(.move, move, body: 0)
            case 7, 8, 13:
                moveTarget += Vec2(x: 0.0, y: 1e-3)
                world.moveHand(.move, to: moveTarget, body: 0)
            case 9: world.setPinned(true, body: 0)
            case 10: world.setPinned(false, body: 0)
            case 12: world.endHand(.grab, body: 0)
            case 14:
                world.endHand(.move, body: 0)
                var grab = handGrabAt(kernel, vertex: 12)
                grab.target += Vec2(x: -1e-3, y: 0.0)
                world.beginHand(.grab, grab, body: 0)
            default: break
            }
        }, check: { segment in
            try expect(segment.handDissipation >= 0.0, "hand dissipation must be >= 0: \(segment.handDissipation)")
        })
    }
    let coarse = try eventRun(substeps: 8)
    let fine = try eventRun(substeps: 16)
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * fine.scale,
               "hand events: residual must be first order: ratio \(ratio) extrapolated \(extrapolated) residual \(fine.residual) of |input| \(fine.scale)")
    try expect(abs(fine.balance) >= 10.0 * abs(fine.residual), "hand events: without the hand work the balance must not close: \(fine.balance)")
    print("G8 " + closedForm.joined(separator: " ") + " | events: residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) |input|(16)=\(fine.scale) balanceWithoutInput(16)=\(fine.balance)")
}

private func testG9PinnedAndDiagnostics() throws {
    // (i) A pinned body keeps its grab selection without E_grab: bitwise the free run, zero hand work, no reading.
    // (ii) With grab and move active, the diagnostics switched off leave the state bitwise unchanged and report NaN work and
    // dissipation and no readings.
    let body = try handDisc()
    var free = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270))
    var pinned = free
    pinned.setPinned(true, body: 0)
    let anchor = handGrabAt(body, vertex: 0)
    pinned.beginHand(.grab, anchor, body: 0)
    for frame in 1...6 {
        pinned.moveHand(.grab, to: anchor.target + Vec2(x: 2e-3 * Double(frame), y: 0.0), body: 0)
        let a = free.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -gStandard))
        let b = pinned.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -gStandard))
        try expect(a.stopReason.isSuccess && b.stopReason.isSuccess && b.segments.allSatisfy { $0.handWork == 0.0 && $0.handReadings.isEmpty }, "pinned frame \(frame)")
    }
    try expect(stateHash(free) == stateHash(pinned) && pinned.hands.anchors[0][0] != nil, "pinned: state bitwise the free run with the grab kept")
    func run(_ diagnostics: WorldDiagnostics) throws -> (hash: String, work: [Double], readings: Int) {
        let body = try handDisc(airDrag: 1e-2)
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, diagnostics: diagnostics))
        var grab = handGrabAt(body, vertex: 0)
        grab.target += Vec2(x: 1e-3, y: 0.0)
        world.beginHand(.grab, grab, body: 0)
        world.beginHand(.move, HandAnchor.move(kernel: body, gravity: gStandard), body: 0)
        var work: [Double] = []
        var readings = 0
        for frame in 1...8 {
            world.moveHand(.grab, to: grab.target + Vec2(x: 1e-3 * Double(frame), y: 0.0), body: 0)
            if frame == 5 { world.setPinned(true, body: 0) }
            let step = world.step(dt: frameDt, substeps: 2, gravity: .zero)
            try expect(step.stopReason.isSuccess, "diagnostics frame \(frame): \(step.stopReason)")
            work += step.segments.flatMap { [$0.handWork, $0.handDissipation] }
            readings += step.segments.reduce(0) { $0 + $1.handReadings.count }
        }
        return (stateHash(world), work, readings)
    }
    let on = try run(.all)
    let off = try run(.none)
    let ledgerOff = try run(WorldDiagnostics(ledger: false))
    try expect(on.hash == off.hash && on.hash == ledgerOff.hash, "diagnostics off must leave the state bitwise unchanged")
    try expect(off.work.allSatisfy(\.isNaN) && off.readings == 0 && on.readings == 2 * 8 + 8 && on.work.allSatisfy(\.isFinite), "off: NaN work and no readings; on: \(on.readings) readings")
    print("G9 pinnedBitwiseFree=true grabKept=true diagnosticsOffBitwise=true readingsOn=\(on.readings) stateHash=\(on.hash)")
}

// MARK: Phase 3 C-a layer filter, pair states and the separation potential (design C.4 C1-C3, CD1 precondition)

/// Layer disc: 24-gon of radius r fanned to its centre, mu 60 N/m, 2 g per particle (M = 0.05 kg for 24 + 1 particles),
/// tau 0.04; fixed particles get zero velocity.
private func layerDisc(center: Vec2, radius: Double = 0.02, count: Int = 24, velocity: Vec2 = .zero, fixed: Set<Int> = [], airDrag: Double = 0.0) throws -> Kernel {
    let velocities = (0...count).map { fixed.contains($0) ? Vec2.zero : velocity }
    return try fanKernel(boundary: circle(center: center, radius: radius, count: count), center: center, mu: 60.0, mass: 2e-3,
                         velocities: velocities, fixed: fixed, airDrag: airDrag, tau: 0.04)
}

private func translated(_ kernel: Kernel, by offset: Vec2) -> Kernel {
    var moved = kernel
    moved.state.positions = kernel.state.positions.map { $0 + offset }
    moved.state.previousPositions = moved.state.positions
    return moved
}

/// Overlap area of the material domains of two bodies (P3ContactMath, the function the World uses).
private func materialOverlap(_ a: [Vec2], _ ringsA: [Ring], _ b: [Vec2], _ ringsB: [Ring]) -> PolygonOverlap {
    let n = a.count
    return PolygonOverlapMath.overlap(positions: a + b, first: ringsA, second: ringsB.map { Ring(indices: $0.indices.map { $0 + n }, role: $0.role) })
}

private func overlapArea(_ world: World, _ a: Int, _ b: Int) -> Double {
    materialOverlap(world.bodies[a].kernel.state.positions, world.bodies[a].kernel.reference.rings, world.bodies[b].kernel.state.positions, world.bodies[b].kernel.reference.rings).area
}

/// Offset s along +x of `b` (placed at its own positions + s) at which its material overlap with `a` is `target`
/// (bisection on [0, range], the overlap decreasing in s).
private func overlapOffset(_ target: Double, a: Kernel, b: Kernel, range: Double) -> Double {
    var lower = 0.0, upper = range
    for _ in 0..<80 {
        let middle = 0.5 * (lower + upper)
        let area = materialOverlap(a.state.positions, a.reference.rings, b.state.positions.map { $0 + Vec2(x: middle, y: 0.0) }, b.reference.rings).area
        if area > target { lower = middle } else { upper = middle }
    }
    return 0.5 * (lower + upper)
}

/// E_sep closed form: P_sep Hub(A; A_c), P_sep = F_sep / (2 sqrt(A_small / pi)), F_sep = 0.1 N, A_c = 1 cm^2.
private func separationClosedForm(area: Double, normalAreas: [Double]) -> (energy: Double, pressure: Double, slope: Double) {
    let pressure = 0.1 / (2.0 * sqrt(normalAreas.min()! / Double.pi))
    let ac = 1e-4
    let hub = area <= ac ? area * area / (2.0 * ac) : area - 0.5 * ac
    return (pressure * hub, pressure, pressure * min(area / ac, 1.0))
}

private func kineticEnergy(_ world: World) -> Double {
    world.bodies.reduce(0.0) { total, body in
        total + zip(body.kernel.state.velocities, body.kernel.state.inverseMasses).reduce(0.0) { $0 + ($1.1 > 0.0 ? 0.5 * $1.0.lengthSquared / $1.1 : 0.0) }
    }
}

private func sameState(_ a: World, _ bodyA: Int, _ b: World, _ bodyB: Int) -> Bool {
    a.bodies[bodyA].kernel.state.positions == b.bodies[bodyB].kernel.state.positions && a.bodies[bodyA].kernel.state.velocities == b.bodies[bodyB].kernel.state.velocities
}

private func testC1LayersDoNotInteract() throws {
    // (a) Two round normal bodies in different layers: A (back) starts 56 mm into B (normal) and moves through it at
    // 0.5 m/s, zero gravity. Every frame both are bitwise the bodies alone; the pair enters no island, seed, row or check.
    let asset = try loadAsset("round")
    let roundA = try assetKernel(asset, positions: asset.materialNormal.map { $0 + Vec2(x: -0.25, y: 0.0) }, velocity: Vec2(x: 0.5, y: 0.0))
    let roundB = try assetKernel(asset)
    var world = try World(bodies: [roundA, roundB], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
    var aloneA = try World(bodies: [roundA], configuration: WorldConfiguration(boundaryDrag: .decision270))
    var aloneB = try World(bodies: [roundB], configuration: WorldConfiguration(boundaryDrag: .decision270))
    try expect(world.pairState(0, 1) == .excluded && overlapArea(world, 0, 1) > 0.0, "the rounds must start overlapping in different layers")
    for frame in 0..<30 {
        let r = world.step(gravity: .zero), ra = aloneA.step(gravity: .zero), rb = aloneB.step(gravity: .zero)
        try expect(r.stopReason.isSuccess && ra.stopReason.isSuccess && rb.stopReason.isSuccess, "rounds frame \(frame): \(r.stopReason)")
        try expect(r.segments.allSatisfy { $0.islands == [[0], [1]] && $0.crossRows == 0 && $0.seedConstraints == 0 && $0.outer.allSatisfy { $0.crossRows == 0 } && $0.pairTransitions.isEmpty },
                   "rounds frame \(frame): the excluded pair must enter no island, seed or row")
        try expect(sameState(world, 0, aloneA, 0) && sameState(world, 1, aloneB, 0), "rounds frame \(frame): each round must move bitwise as alone")
    }
    let roundOverlap = overlapArea(world, 0, 1)
    // (b) Windows of another layer: disc A (back) runs through a normal window, disc B (normal) through a back window, both
    // at 0.3 m/s; each is bitwise the disc alone without windows. (c) A back disc against a back window is blocked.
    let normalWindow = KinematicWindow(radius: 0.005, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: 0.025, right: 0.08, bottom: -0.05, top: 0.05))])
    var backWindow = KinematicWindow(radius: 0.005, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: 0.025, right: 0.08, bottom: 0.25, top: 0.35))])
    backWindow.layer = .back
    let discA = try layerDisc(center: .zero, velocity: Vec2(x: 0.3, y: 0.0))
    let discB = try layerDisc(center: Vec2(x: 0.0, y: 0.3), velocity: Vec2(x: 0.3, y: 0.0))
    var windowed = try World(bodies: [discA, discB], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [normalWindow, backWindow]), layers: [.back, .normal])
    var aloneDiscA = try World(bodies: [discA], configuration: WorldConfiguration(boundaryDrag: .decision270)), aloneDiscB = try World(bodies: [discB], configuration: WorldConfiguration(boundaryDrag: .decision270))
    try expect(windowed.pairState(body: 0, external: 0) == .excluded && windowed.pairState(body: 0, external: 1) == .admitted
               && windowed.pairState(body: 1, external: 0) == .admitted && windowed.pairState(body: 1, external: 1) == .excluded, "window pair states")
    for frame in 0..<24 {
        let r = windowed.step(gravity: .zero)
        _ = aloneDiscA.step(gravity: .zero)
        _ = aloneDiscB.step(gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.allSatisfy { $0.externalRows == 0 && $0.outer.allSatisfy { $0.externalRows == 0 } }, "windows frame \(frame): \(r.stopReason)")
        try expect(sameState(windowed, 0, aloneDiscA, 0) && sameState(windowed, 1, aloneDiscB, 0), "windows frame \(frame): each disc must move bitwise as alone")
    }
    let insideA = windowed.bodies[0].kernel.state.positions.map(\.x).max()! - 0.025
    var blocked = try World(bodies: [discB], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [backWindow]), layers: [.back])
    var rows = 0
    var gap = Double.infinity
    for frame in 0..<24 {
        let r = blocked.step(gravity: .zero)
        try expect(r.stopReason.isSuccess, "blocked frame \(frame): \(r.stopReason)")
        rows = max(rows, r.segments.map(\.externalRows).max()!)
        gap = min(gap, r.segments.compactMap(\.minimumExternalGap).min() ?? .infinity)
    }
    let blockedRight = blocked.bodies[0].kernel.state.positions.map(\.x).max()!
    try expect(rows > 0 && gap > 0.0 && blockedRight < 0.025 && centroidVelocity(blocked.bodies[0].kernel.state).x < 0.0,
               "a back disc must be stopped by a back window: rows \(rows), gap \(gap), right \(blockedRight)")
    print("C1 rounds: frames=30 bitwise=true islandsSeparate=true endOverlap=\(roundOverlap)m2 | windows: frames=24 bitwise=true discAInsideNormalWindow=\(insideA)m | sameLayer: rows=\(rows) minGap=\(gap) right=\(blockedRight) vx=\(centroidVelocity(blocked.bodies[0].kernel.state).x)")
}

private func testC2BodyPairDeferral() throws {
    // Design C2: A (back) overlaps B (normal) by 10, 50 or 200 mm^2 at rest, zero gravity; A returns to the normal layer.
    // The first piece defers the pair (excluded -> deferred, boundaries intersect) and switches on E_sep(x0); while
    // deferred no barrier row, no seed constraint and the two discs share one island; every piece start before the
    // admission is not strictly legal and the first strictly legal one admits the pair and books E_AB(x0); after it 0.5 s
    // with a positive gap and no crossing. Failure: not admitted within 2 s.
    var summary: [String] = []
    for target in [10e-6, 50e-6, 200e-6] {
        let a = try layerDisc(center: .zero)
        let s = overlapOffset(target, a: a, b: a, range: 0.04)
        let b = translated(a, by: Vec2(x: s, y: 0.0))
        var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
        let normalAreas = [a.reference.fillCurve.normalArea, b.reference.fillCurve.normalArea]
        let closed = separationClosedForm(area: overlapArea(world, 0, 1), normalAreas: normalAreas)
        world.setLayer(.normal, body: 0)
        try expect(world.layers == [.back, .normal] && world.pairState(0, 1) == .excluded, "\(target): the command waits for the next piece start")
        var admittedAt: Int?
        var pieces = 0
        var maxCentroidSpeed = 0.0
        var minGap = Double.infinity
        var admissionEnergy = 0.0
        while pieces < 600 {
            let x0 = world.bodies.map(\.kernel.state.positions)
            let check = world.bodyPairBlock(0, 1, positions: x0)
            let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(r.stopReason.isSuccess && r.segments.count == 1, "\(target) piece \(pieces): \(r.stopReason)")
            let segment = r.segments[0]
            if pieces == 0 {
                let expected = [WorldPairTransition(time: 0.0, pair: .bodies(0, 1), from: .excluded, to: .deferred, block: .boundariesIntersect, switchedEnergy: 0.0, separationSwitched: world.separationEnergy(0, 1, positions: x0))]
                try expect(segment.pairTransitions == expected && segment.separationAdmission == expected[0].separationSwitched && world.layers == [.normal, .normal],
                           "\(target): the first piece must defer the pair and book E_sep(x0): \(segment.pairTransitions)")
                try expect(abs(segment.separationAdmission - closed.energy) <= 1e-12 * closed.energy, "\(target): E_sep(x0) \(segment.separationAdmission) vs closed form \(closed.energy)")
            }
            let admission = segment.pairTransitions.first { $0.to == .admitted }
            if admittedAt == nil {
                if let admission {
                    guard check.block == nil, let energy = check.energy, energy.isFinite else { throw TestFailure.assertion("\(target): admitted at a piece start that is not strictly legal: \(check)") }
                    try expect(admission.from == .deferred && admission.switchedEnergy == energy && admission.separationSwitched == 0.0 && segment.admissionEnergy == energy && segment.separationRelease == 0.0,
                               "\(target): the admission must book E_AB(x0) = \(energy): \(admission)")
                    admittedAt = pieces
                    admissionEnergy = energy
                } else {
                    try expect(check.block != nil, "\(target) piece \(pieces): a strictly legal piece start must admit the pair at once")
                    try expect(segment.islands == [[0, 1]] && segment.crossRows == 0 && segment.outer.allSatisfy { $0.crossRows == 0 } && segment.seedConstraints == 0 && segment.deferredBodyPairs == 1,
                               "\(target) piece \(pieces): the deferred pair must share one island without barrier rows or seed constraints")
                }
            } else {
                try expect(world.pairState(0, 1) == .admitted && world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil && (segment.minimumCrossGap ?? 0.0) > 0.0,
                           "\(target) piece \(pieces): after admission the discs must not cross")
                minGap = min(minGap, segment.minimumCrossGap!)
            }
            for body in world.bodies { maxCentroidSpeed = max(maxCentroidSpeed, centroidVelocity(body.kernel.state).length) }
            pieces += 1
            if let at = admittedAt, pieces - at > 120 { break }
        }
        guard let at = admittedAt else { throw TestFailure.assertion("\(target): the pair must separate and be admitted within 2 s") }
        try expect(at < 480, "\(target): admitted after 2 s (piece \(at))")
        summary.append("A_ov=\(target) E_sep0=\(closed.energy) admittedAtPiece=\(at) (t=\(Double(at) * hSegment)s) admissionEnergy=\(admissionEnergy) maxCentroidSpeed=\(maxCentroidSpeed) minGapAfter=\(minGap)")
    }
    // (b) A back disc whose tip is 0.5 h (1e-3 h) from B's tip returns to the normal layer: strictly legal at once, so the
    // first piece start defers and admits it and books E_AB(x0) > 0; the discs are pushed apart with no more than that.
    for gapFraction in [0.5, 1e-3] {
        let a = try layerDisc(center: .zero)
        let b = translated(a, by: Vec2(x: 0.04 + gapFraction * hContact, y: 0.0))
        var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
        let e0 = world.bodyPairEnergy(0, 1, positions: world.bodies.map(\.kernel.state.positions))
        world.setLayer(.normal, body: 0)
        var booked = 0.0
        var gap = Double.infinity
        for piece in 0..<48 {
            let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(r.stopReason.isSuccess, "gap \(gapFraction)h piece \(piece): \(r.stopReason)")
            let segment = r.segments[0]
            if piece == 0 {
                try expect(segment.pairTransitions == [
                    WorldPairTransition(time: 0.0, pair: .bodies(0, 1), from: .excluded, to: .deferred, block: nil, switchedEnergy: 0.0, separationSwitched: 0.0),
                    WorldPairTransition(time: 0.0, pair: .bodies(0, 1), from: .deferred, to: .admitted, block: nil, switchedEnergy: e0, separationSwitched: -0.0),
                ], "gap \(gapFraction)h: the first piece start must defer and admit the pair with E_AB(x0): \(segment.pairTransitions)")
            }
            booked += segment.admissionEnergy + segment.separationAdmission + segment.separationRelease + segment.releaseEnergy
            gap = min(gap, segment.minimumCrossGap ?? .infinity)
        }
        let stored = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        let kinetic = kineticEnergy(world)
        let apart = centroidVelocity(world.bodies[1].kernel.state).x - centroidVelocity(world.bodies[0].kernel.state).x
        try expect(e0 > 0.0 && e0.isFinite && booked == e0 && gap > 0.0 && kinetic + stored <= e0 && apart > 0.0,
                   "gap \(gapFraction)h: pushed apart with no more than E0: E0 \(e0), booked \(booked), KE \(kinetic) + stored \(stored), gap \(gap), apart \(apart)")
        summary.append("near gap=\(gapFraction)h E0=\(e0) endKE=\(kinetic) endStored=\(stored) separating=\(apart) minGap=\(gap)")
    }
    // (c) A back disc approaching B at 1 m/s with 2 mm between the tips returns to the normal layer: the pair is admitted
    // at the first piece start and takes part in that piece's seed (the piece moves A 4.2 mm, more than the gap), so the
    // first piece has seed constraints and no split, and the discs never cross.
    do {
        let a = try layerDisc(center: .zero, velocity: Vec2(x: 1.0, y: 0.0))
        let b = try layerDisc(center: Vec2(x: 0.042, y: 0.0))
        var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
        world.setLayer(.normal, body: 0)
        var firstSeed = 0
        var splits = 0
        var gap = Double.infinity
        for piece in 0..<48 {
            let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(r.stopReason.isSuccess, "approach piece \(piece): \(r.stopReason)")
            splits += r.splits
            if piece == 0 {
                try expect(r.segments.count == 1 && r.segments[0].pairTransitions.map(\.to) == [.deferred, .admitted] && r.segments[0].seedConstraints > 0,
                           "approach: the pair admitted at the piece start must be in that piece's seed: pieces \(r.segments.count), seed \(r.segments.map(\.seedConstraints)), \(r.segments.map(\.pairTransitions))")
                firstSeed = r.segments[0].seedConstraints
            }
            gap = min(gap, r.segments.compactMap(\.minimumCrossGap).min() ?? .infinity)
            try expect(world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "approach piece \(piece): crossing")
        }
        try expect(splits == 0 && gap > 0.0, "approach: splits \(splits), gap \(gap)")
        summary.append("approach 1m/s: firstPieceSeedConstraints=\(firstSeed) splits=0 minGap=\(gap)")
    }
    // (d) A small disc (r 8 mm) wholly inside B's material (r 30 mm, 36 edges), centred and 10 mm off centre, returns to the
    // normal layer: the boundaries do not intersect, so the first piece defers the pair with materialContainment, and no
    // piece start where a boundary vertex of A lies in B's material (checked here independently) admits it. E_sep then
    // only squeezes A (A_ov = area(A), no net force): the pair stays deferred (design C.5, left to P3-H).
    for offset in [0.0, 0.01] {
        let a = try layerDisc(center: Vec2(x: offset, y: 0.0), radius: 0.008)
        let b = try layerDisc(center: .zero, radius: 0.03, count: 36)
        var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
        let ringsA = a.reference.rings, ringsB = b.reference.rings
        let area0 = Geometry.netArea(positions: a.state.positions, rings: ringsA)
        world.setLayer(.normal, body: 0)
        var containedPieces = 0
        for piece in 0..<240 {
            let x0 = world.bodies.map(\.kernel.state.positions)
            let contained = world.bodies[0].boundaryVertices.contains { World.pointInMaterial(x0[0][$0], rings: ringsB, positions: x0[1]) }
            let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(r.stopReason.isSuccess && r.segments.count == 1, "contained \(offset) piece \(piece): \(r.stopReason)")
            if piece == 0 {
                let expected = [WorldPairTransition(time: 0.0, pair: .bodies(0, 1), from: .excluded, to: .deferred, block: .materialContainment, switchedEnergy: 0.0, separationSwitched: world.separationEnergy(0, 1, positions: x0))]
                try expect(contained && r.segments[0].pairTransitions == expected, "contained \(offset): the first piece must defer the pair with materialContainment: \(r.segments[0].pairTransitions)")
            }
            if contained {
                containedPieces += 1
                try expect(world.pairState(0, 1) != .admitted, "contained \(offset) piece \(piece): a body inside the other's material must not be admitted")
            }
        }
        let positions = world.bodies.map(\.kernel.state.positions)
        let areaRatio = Geometry.netArea(positions: positions[0], rings: ringsA) / area0
        summary.append("contained offset=\(offset) containedPieces=\(containedPieces)/240 state=\(world.pairState(0, 1)) areaRatio=\(areaRatio) E_sep=\(world.separationEnergy(0, 1, positions: positions)) centroidSpeedA=\(centroidVelocity(world.bodies[0].kernel.state).length)")
    }
    print("C2 " + summary.joined(separator: " | "))
}

private func testC3ExclusionReleases() throws {
    // Design C3: an admitted pair switched to another layer (or a removing body leaving the ground) is excluded at the next
    // piece start: its potential leaves at once and releaseEnergy = -E_pair(x0); positions are not touched (only forces
    // jump) and the pair then takes part in nothing. (a) two discs colliding, (b) a disc pressed on a window, (c) a disc
    // resting on the ground.
    var summary: [String] = []
    func pressUntilContact(_ world: inout World, rows: (WorldSegmentDiagnostic) -> Int, label: String) throws {
        var streak = 0
        for piece in 0..<240 {
            let r = world.step(dt: hSegment, substeps: 1, gravity: world.configuration.ground == nil ? .zero : Vec2(x: 0.0, y: -gStandard))
            try expect(r.stopReason.isSuccess, "\(label) piece \(piece): \(r.stopReason)")
            streak = rows(r.segments[0]) > 0 ? streak + 1 : 0
            if streak == 3 { return }
        }
        throw TestFailure.assertion("\(label): no sustained contact")
    }
    func excludeStep(_ world: inout World, expected: Double, pair: WorldPairKey, label: String) throws -> WorldSegmentDiagnostic {
        let x0 = world.bodies.map(\.kernel.state.positions)
        let t0 = world.time
        let speed = world.bodies.map { $0.kernel.state.velocities.map(\.length).max()! }.max()!
        let r = world.step(dt: hSegment, substeps: 1, gravity: world.configuration.ground == nil ? .zero : Vec2(x: 0.0, y: -gStandard))
        try expect(r.stopReason.isSuccess, "\(label): \(r.stopReason)")
        let segment = r.segments[0]
        try expect(expected > 0.0 && segment.pairTransitions == [WorldPairTransition(time: t0, pair: pair, from: .admitted, to: .excluded, block: nil, switchedEnergy: -expected, separationSwitched: 0.0)]
                   && segment.releaseEnergy == -expected, "\(label): release must be -E_pair(x0) = \(-expected): \(segment.pairTransitions) \(segment.releaseEnergy)")
        let jump = zip(world.bodies, x0).map { body, start in zip(body.kernel.state.previousPositions, start).allSatisfy { $0 == $1 } }
        let moved = zip(world.bodies, x0).map { maxDistance($0.kernel.state.positions, $1) }.max()!
        try expect(jump.allSatisfy { $0 } && moved <= 2.0 * speed * hSegment, "\(label): positions must stay continuous: moved \(moved) vs speed h \(speed * hSegment)")
        return segment
    }
    // (a)
    var discs = try World(bodies: [try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0)), try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0))], configuration: WorldConfiguration(boundaryDrag: .decision270))
    try pressUntilContact(&discs, rows: \.crossRows, label: "discs")
    let eAB = discs.bodyPairEnergy(0, 1, positions: discs.bodies.map(\.kernel.state.positions))
    discs.setLayer(.front, body: 0)
    let cut = try excludeStep(&discs, expected: eAB, pair: .bodies(0, 1), label: "discs")
    try expect(cut.islands == [[0], [1]] && discs.pairState(0, 1) == .excluded, "discs: the excluded pair must leave the island")
    for piece in 0..<24 {
        let r = discs.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments[0].crossRows == 0, "discs after piece \(piece): \(r.stopReason)")
    }
    summary.append("discs E_AB(x0)=\(eAB) overlapAfter=\(overlapArea(discs, 0, 1))")
    // (b)
    let window = KinematicWindow(radius: 0.005, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: 0.021, right: 0.08, bottom: -0.05, top: 0.05))])
    var pressed = try World(bodies: [try layerDisc(center: .zero, velocity: Vec2(x: 0.2, y: 0.0))], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [window]))
    try pressUntilContact(&pressed, rows: \.externalRows, label: "window")
    let layout = pressed.makeLayout(bodyIndices: [0])
    let eAW = pressed.externalContact(layout: layout, positions: pressed.islandPositions(layout: layout, bodyPositions: [pressed.bodies[0].kernel.state.positions]), body: 0, obstacle: 0).energy
    pressed.setLayer(.back, body: 0)
    _ = try excludeStep(&pressed, expected: eAW, pair: .external(body: 0, external: 0), label: "window")
    for piece in 0..<24 {
        let r = pressed.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments[0].externalRows == 0, "window after piece \(piece): \(r.stopReason)")
    }
    let inside = pressed.bodies[0].kernel.state.positions.map(\.x).max()! - 0.021
    try expect(inside > 0.0, "window: the excluded disc must enter the window's area: \(inside)")
    summary.append("window E_AW(x0)=\(eAW) inside=\(inside)")
    // (c)
    var resting = try World(bodies: [try layerDisc(center: Vec2(x: 0.0, y: 0.02 + 2.0 * hContact))], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)))
    try pressUntilContact(&resting, rows: \.groundRows, label: "ground")
    let eG = resting.groundPairEnergy(0, positions: resting.bodies.map(\.kernel.state.positions))
    resting.setRemoving(true, body: 0)
    _ = try excludeStep(&resting, expected: eG, pair: .ground(body: 0), label: "ground")
    for piece in 0..<48 {
        let r = resting.step(dt: hSegment, substeps: 1, gravity: Vec2(x: 0.0, y: -gStandard))
        try expect(r.stopReason.isSuccess && r.segments[0].groundRows == 0, "ground after piece \(piece): \(r.stopReason)")
    }
    let below = resting.bodies[0].kernel.state.positions.map(\.y).min()!
    try expect(below < 0.0 && resting.groundPairState(body: 0) == .excluded, "ground: the removing disc must fall through: \(below)")
    summary.append("ground E_ground(x0)=\(eG) lowest=\(below)")
    print("C3 " + summary.joined(separator: " | "))
}

private func testC7SeparationPotentialInWorld() throws {
    // E_sep wiring: bodies X (normal, far), A (back, r 20 mm) and B (normal, r 30 mm, one fixed particle); A returns to the
    // normal layer, so (A, B) is deferred. On the island [A, B] (B has a DOF offset) the assembled energy exceeds the
    // excluded one by the closed form P_sep Hub(A_ov; A_c), P_sep from the smaller body; the gradient difference matches
    // central differences; the quadratic segment (0.4 A_c) adds exactly one row (P A/A_c, P/A_c, grad A_ov over the free
    // DOFs), the linear segment (3 A_c) no row and the gradient P grad A_ov. The stored energy contains E_sep.
    var summary: [String] = []
    for target in [0.4e-4, 3e-4] {
        let a = try layerDisc(center: .zero)
        let bBase = try layerDisc(center: .zero, radius: 0.03, count: 36, fixed: [5])
        let s = overlapOffset(target, a: a, b: bBase, range: 0.06)
        let b = translated(bBase, by: Vec2(x: s, y: 0.0))
        let x = try layerDisc(center: Vec2(x: 0.0, y: 0.5))
        let excluded = try World(bodies: [x, a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.normal, .back, .normal])
        var deferred = excluded
        deferred.setLayer(.normal, body: 1)
        let positions = excluded.bodies.map(\.kernel.state.positions)
        let record = deferred.advancePairStates(x0: positions, frames: deferred.committedExternal)
        try expect(deferred.pairState(1, 2) == .deferred && deferred.pairState(0, 1) == .admitted && deferred.pairState(0, 2) == .admitted
                   && record.transitions.map(\.pair) == [.bodies(0, 1), .bodies(0, 1), .bodies(1, 2)] && record.transitions[1].to == .admitted,
                   "\(target): transitions \(record.transitions)")
        let layout = deferred.makeLayout(bodyIndices: [1, 2])
        let excludedLayout = excluded.makeLayout(bodyIndices: [1, 2])
        // A generic state: B shifted 0.1 mm down and A given a small shear, start and target at the rest positions.
        var bodyPositions = [positions[1], positions[2]]
        for i in bodyPositions[0].indices { bodyPositions[0][i] += Vec2(x: 1e-4 * bodyPositions[0][i].y, y: 0.0) }
        for i in bodyPositions[1].indices where i != 5 { bodyPositions[1][i] += Vec2(x: 0.0, y: -1e-4) }
        let start = [positions[1], positions[2]]
        func systems(_ island: [Vec2]) -> (d: GlobalEnergySystem, e: GlobalEnergySystem) {
            (deferred.assemble(layout: layout, positions: island, substepStart: start, inertialTarget: start, h: hSegment).system,
             excluded.assemble(layout: excludedLayout, positions: island, substepStart: start, inertialTarget: start, h: hSegment).system)
        }
        let island = deferred.islandPositions(layout: layout, bodyPositions: bodyPositions)
        let (sd, se) = systems(island)
        let overlap = materialOverlap(bodyPositions[0], a.reference.rings, bodyPositions[1], b.reference.rings)
        let closed = separationClosedForm(area: overlap.area, normalAreas: [a.reference.fillCurve.normalArea, b.reference.fillCurve.normalArea])
        let potential = deferred.separationPotential(1, 2)
        try expect(potential.pressure == closed.pressure && closed.pressure == 0.1 / (2.0 * sqrt(a.reference.fillCurve.normalArea / Double.pi)), "\(target): P_sep must come from the smaller body")
        let energyDifference = sd.energy - se.energy
        try expect(abs(energyDifference - closed.energy) <= 1e-9 * closed.energy, "\(target): energy increment \(energyDifference) vs closed form \(closed.energy)")
        // Central differences of the energy increment on every free DOF.
        var worst = 0.0
        var scale = 0.0
        let gradientDifference = zip(sd.gradient, se.gradient).map { $0 - $1 }
        for particle in 0..<layout.particleCount where layout.dofByParticle[particle] >= 0 {
            for axis in 0..<2 {
                let step = 1e-8
                var plus = island, minus = island
                if axis == 0 { plus[particle].x += step; minus[particle].x -= step } else { plus[particle].y += step; minus[particle].y -= step }
                let p = systems(plus), m = systems(minus)
                let fd = ((p.d.energy - p.e.energy) - (m.d.energy - m.e.energy)) / (2.0 * step)
                let analytic = gradientDifference[layout.dofByParticle[particle] + axis]
                worst = max(worst, abs(fd - analytic))
                scale = max(scale, abs(analytic))
            }
        }
        try expect(worst <= 1e-6 * scale, "\(target): gradient against central differences: \(worst) of \(scale)")
        // Rows and gradient form.
        var expectedJacobian: [GlobalEnergyJacobianEntry] = []
        var gradientA = Array(repeating: 0.0, count: layout.dofCount)
        for particle in 0..<layout.particleCount {
            let base = layout.dofByParticle[particle]
            let local = particle < layout.particleCounts[0] ? particle : particle - layout.particleCounts[0]
            let value = particle < layout.particleCounts[0] ? overlap.gradient[local] : overlap.gradient[layout.particleCounts[0] + local]
            if base < 0 { continue }
            gradientA[base] = value.x
            gradientA[base + 1] = value.y
            if value.x != 0.0 { expectedJacobian.append(GlobalEnergyJacobianEntry(dof: base, value: value.x)) }
            if value.y != 0.0 { expectedJacobian.append(GlobalEnergyJacobianEntry(dof: base + 1, value: value.y)) }
        }
        let secondBody = expectedJacobian.filter { $0.dof >= layout.bodyDOFMaps[0].filter { $0 >= 0 }.count * 2 }.count
        let fixedDOFs = layout.dofByParticle[layout.particleCounts[0] + 5]
        try expect(secondBody > 0 && fixedDOFs < 0, "\(target): the Jacobian must reach the second body's free DOFs")
        let formError = zip(gradientDifference, gradientA).reduce(0.0) { max($0, abs($1.0 - closed.slope * $1.1)) }
        try expect(formError <= 1e-12 * closed.slope * gradientA.map(abs).max()!, "\(target): gradient must be P_sep Hub'(A) grad A: \(formError)")
        if overlap.area <= 1e-4 {
            let row = sd.lowRankRows.last!
            try expect(sd.lowRankRows.count == se.lowRankRows.count + 1 && abs(row.firstDerivative - closed.slope) <= 1e-12 * closed.slope
                       && row.secondDerivative == closed.pressure / 1e-4 && row.jacobian.map(\.dof) == expectedJacobian.map(\.dof)
                       && zip(row.jacobian, expectedJacobian).allSatisfy { $0.value == $1.value } && sd.baseGradient == se.baseGradient,
                       "\(target): the quadratic segment must add one row (P A/A_c, P/A_c, grad A)")
        } else {
            let baseDifference = zip(sd.baseGradient, se.baseGradient).map { $0 - $1 }
            try expect(sd.lowRankRows.count == se.lowRankRows.count && zip(baseDifference, gradientA).allSatisfy { abs($0 - closed.pressure * $1) <= 1e-12 * closed.pressure * abs($1) + 1e-18 },
                       "\(target): the linear segment must add no row and P grad A to the base gradient")
        }
        let stored = deferred.storedEnergy(positions: [positions[0], bodyPositions[0], bodyPositions[1]]) - excluded.storedEnergy(positions: [positions[0], bodyPositions[0], bodyPositions[1]])
        try expect(abs(stored - closed.energy) <= 1e-9 * closed.energy, "\(target): the stored energy must contain E_sep: \(stored) vs \(closed.energy)")
        summary.append("A_ov=\(overlap.area) P_sep=\(closed.pressure) E_sep=\(closed.energy) dE=\(energyDifference) fdErr=\(worst / scale) rows+\(sd.lowRankRows.count - se.lowRankRows.count) secondBodyEntries=\(secondBody)")
    }
    print("C7 " + summary.joined(separator: " | "))
}

private func testC8ExcludedAndDeferredPairsStayOut() throws {
    // An excluded overlap (A back, B normal, 300 mm^2) is no end-state violation, is invisible to the line-search CCD and
    // the space-time event, lets a path of A through B pass the acceptance check and adds no stored energy; C (normal)
    // approaching B is still seen and pushed. A deferred overlap shares an island (E_sep acts on both) without rows or seed
    // constraints.
    let a = try layerDisc(center: .zero)
    let s = overlapOffset(3e-4, a: a, b: a, range: 0.04)
    let b = translated(a, by: Vec2(x: s, y: 0.0))
    let c = try layerDisc(center: Vec2(x: s + 0.045, y: 0.0), velocity: Vec2(x: -0.3, y: 0.0))
    var world = try World(bodies: [a, b, c], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal, .normal])
    let positions = world.bodies.map(\.kernel.state.positions)
    try expect(world.endStateViolation(positions) == nil, "an excluded overlap must not be an end-state violation")
    let layout = world.makeLayout(bodyIndices: [0, 1, 2])
    let island = world.islandPositions(layout: layout, bodyPositions: positions)
    let zero = Array(repeating: Vec2.zero, count: island.count)
    let unfiltered = BoundaryCCD.earliestContactFraction(positions: island, displacements: zero, edges: layout.ccdEdges, owners: layout.ccdOwners, includeSameOwner: true)
    try expect(unfiltered == 0.0 && world.earliestContactFraction(layout: layout, positions: island, displacements: zero) == nil
               && world.earliestSpaceTimeEvent(layout: layout, positions: island, displacements: zero) == nil, "the CCD must not see the excluded overlap (unfiltered \(String(describing: unfiltered)))")
    var throughA = zero, towardB = zero
    for particle in 0..<layout.particleCounts[0] { throughA[particle] = Vec2(x: 0.01, y: 0.0) }
    for particle in 0..<layout.particleCounts[2] { towardB[layout.particleOffsets[2] + particle] = Vec2(x: -0.01, y: 0.0) }
    let seen = world.earliestContactFraction(layout: layout, positions: island, displacements: towardB)
    try expect(world.earliestContactFraction(layout: layout, positions: island, displacements: throughA) == nil && seen != nil && world.earliestSpaceTimeEvent(layout: layout, positions: island, displacements: towardB) != nil,
               "A through B must be free, C toward B must be seen: \(String(describing: seen))")
    let moved = [positions[0].map { $0 + Vec2(x: 0.01, y: 0.0) }, positions[1], positions[2]]
    try expect(world.pathViolation(x0: positions, x: moved, from: world.committedExternal, to: world.committedExternal) == nil, "the acceptance check must pass A through B")
    let aloneStored = try World(bodies: [a], configuration: WorldConfiguration(boundaryDrag: .decision270)).storedEnergy(positions: [positions[0]]) + (try World(bodies: [b, c], configuration: WorldConfiguration(boundaryDrag: .decision270))).storedEnergy(positions: [positions[1], positions[2]])
    let stored = world.storedEnergy(positions: positions)
    try expect(abs(stored - aloneStored) <= 1e-15 + 1e-12 * abs(aloneStored), "the excluded overlap must add no stored energy: \(stored) vs \(aloneStored)")
    var seedConstraints = 0
    var crossRows = 0
    for frame in 0..<12 {
        let r = world.step(gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.allSatisfy { $0.islands.contains([0]) }, "three discs frame \(frame): \(r.stopReason) \(r.segments.map(\.islands))")
        seedConstraints += r.segments.reduce(0) { $0 + $1.seedConstraints }
        crossRows = max(crossRows, r.segments.map(\.crossRows).max()!)
    }
    try expect(seedConstraints > 0 && crossRows > 0 && centroidVelocity(world.bodies[2].kernel.state).x > -0.3, "C must still hit B: seed \(seedConstraints), rows \(crossRows)")
    var pair = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
    pair.setLayer(.normal, body: 0)
    let r = pair.step(gravity: .zero)
    try expect(r.stopReason.isSuccess && r.segments.allSatisfy { $0.islands == [[0, 1]] && $0.crossRows == 0 && $0.seedConstraints == 0 && $0.separationEnergy > 0.0 && $0.outer.allSatisfy { $0.crossRows == 0 } },
               "a deferred overlap must share one island without rows or constraints: \(r.segments.map(\.islands))")
    // While a pair is deferred nothing else changes bitwise: (i) a far disc D of the same world is bitwise D alone while
    // (A, B) is deferred; (ii) a back disc under a normal window that returns to the normal layer is deferred against the
    // window (body inside the polygon) and moves bitwise as without the window until the pair is admitted.
    let d = try layerDisc(center: Vec2(x: 0.0, y: 0.4), velocity: Vec2(x: 0.05, y: 0.0))
    var triple = try World(bodies: [a, b, d], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal, .normal])
    var aloneD = try World(bodies: [d], configuration: WorldConfiguration(boundaryDrag: .decision270))
    triple.setLayer(.normal, body: 0)
    var deferredPieces = 0
    for piece in 0..<40 {
        let r = triple.step(dt: hSegment, substeps: 1, gravity: .zero)
        _ = aloneD.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && sameState(triple, 2, aloneD, 0), "far disc piece \(piece): bitwise as alone while (A, B) is deferred")
        if triple.pairState(0, 1) == .deferred { deferredPieces += 1 }
    }
    try expect(deferredPieces >= 10, "the pair must stay deferred for a while: \(deferredPieces)")
    let cover = KinematicWindow(radius: 0.0, keyframes: [
        WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: -0.03, right: 0.03, bottom: -0.03, top: 0.03)),
        WindowKeyframe(time: 4.0 * hSegment, rectangle: WindowRectangle(left: -0.03, right: 0.03, bottom: -0.03, top: 0.03)),
        WindowKeyframe(time: 24.0 * hSegment, rectangle: WindowRectangle(left: 0.03, right: 0.09, bottom: -0.03, top: 0.03)),
    ])
    let under = try layerDisc(center: .zero, velocity: Vec2(x: -0.01, y: 0.0))
    var covered = try World(bodies: [under], configuration: WorldConfiguration(boundaryDrag: .decision270, windows: [cover]), layers: [.back])
    var uncovered = try World(bodies: [under], configuration: WorldConfiguration(boundaryDrag: .decision270))
    covered.setLayer(.normal, body: 0)
    var coveredPieces = 0
    var admittedAt: Int?
    for piece in 0..<40 {
        let r = covered.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess, "covered piece \(piece): \(r.stopReason)")
        if piece == 0 {
            try expect(r.segments[0].pairTransitions == [WorldPairTransition(time: 0.0, pair: .external(body: 0, external: 0), from: .excluded, to: .deferred, block: .bodyInsideObstacle, switchedEnergy: 0.0, separationSwitched: 0.0)],
                       "the returning disc must be deferred against the window: \(r.segments[0].pairTransitions)")
        }
        if admittedAt == nil, r.segments[0].pairAdmissions.isEmpty {
            _ = uncovered.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(sameState(covered, 0, uncovered, 0) && r.segments[0].externalRows == 0, "covered piece \(piece): bitwise as without the window while deferred")
            coveredPieces += 1
        } else if admittedAt == nil {
            admittedAt = piece
        }
    }
    try expect(coveredPieces >= 10 && admittedAt != nil, "the window pair must be deferred for a while and then admitted: \(coveredPieces), \(String(describing: admittedAt))")
    print("C8 unfilteredFraction=\(unfiltered!) filtered=nil towardB=\(seen!) acceptanceThrough=nil storedDifference=\(stored - aloneStored) threeDiscs: seedConstraints=\(seedConstraints) crossRows=\(crossRows) | deferred: islands=\(r.segments[0].islands) E_sep=\(r.segments.last!.separationEnergy) farDiscBitwise=true deferredPieces=\(deferredPieces) | window via layer: bitwisePieces=\(coveredPieces) admittedAtPiece=\(admittedAt!)")
}

private func testC9TransitionLedger() throws {
    // Ledger of a transition sequence: two discs collide (0.4 m/s), A is excluded in contact (releaseEnergy), passes into B,
    // returns deferred (+E_sep), is excluded while overlapping (-E_sep), returns again and is admitted once apart. Closed
    // forms at the frame-start pieces; from the end of frame 1 (the collision of frame 1 is the phase-2 barrier impact,
    // whose implicit Euler dissipation is not yet in its first-order range at these substeps) to frame 72, Delta KE + Delta
    // Pi + drag + material - (admission + release + separation admission + separation release) converges at first order
    // (8 and 16 substeps) and closes only with the booked transitions.
    func run(substeps: Int) throws -> (residual: Double, input: Double, scale: Double, balance: Double, kinds: [String]) {
        var world = try World(bodies: [
            try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0), airDrag: 1e-2),
            try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0), airDrag: 1e-2),
        ], configuration: WorldConfiguration(boundaryDrag: .decision270))
        let commands: [Int: WorldLayer] = [2: .front, 8: .normal, 11: .back, 13: .normal]
        let first = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(first.stopReason.isSuccess && first.segments.contains { $0.crossRows > 0 }, "ledger substeps \(substeps): frame 1 must collide")
        let kinetic0 = kineticEnergy(world)
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var dissipation = 0.0, input = 0.0, scale = 0.0
        var kinds: [String] = []
        for frame in 2...72 {
            let x0 = world.bodies.map(\.kernel.state.positions)
            let expectedRelease = world.pairState(0, 1) == .admitted ? -world.bodyPairEnergy(0, 1, positions: x0) : 0.0
            let expectedSeparation = world.separationEnergy(0, 1, positions: x0)
            if let layer = commands[frame] { world.setLayer(layer, body: 0) }
            let step = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
            try expect(step.stopReason.isSuccess, "ledger substeps \(substeps) frame \(frame): \(step.stopReason)")
            for (index, segment) in step.segments.enumerated() {
                for transition in segment.pairTransitions { kinds.append("f\(frame):\(transition.from.rawValue)->\(transition.to.rawValue)") }
                if index == 0, commands[frame] != nil, let transition = segment.pairTransitions.first {
                    switch (transition.from, transition.to) {
                    case (.admitted, .excluded):
                        try expect(segment.releaseEnergy == expectedRelease && expectedRelease < 0.0, "frame \(frame): release \(segment.releaseEnergy) vs \(expectedRelease)")
                    case (.excluded, .deferred):
                        try expect(segment.separationAdmission == expectedSeparation && expectedSeparation > 0.0, "frame \(frame): E_sep on \(segment.separationAdmission) vs \(expectedSeparation)")
                    case (.deferred, .excluded):
                        try expect(segment.separationRelease == -expectedSeparation && expectedSeparation > 0.0, "frame \(frame): E_sep off \(segment.separationRelease) vs \(-expectedSeparation)")
                    default:
                        break
                    }
                }
                dissipation += segment.dragDissipation + segment.materialDissipation
                let booked = segment.admissionEnergy + segment.releaseEnergy + segment.separationAdmission + segment.separationRelease
                input += booked
                scale += abs(segment.admissionEnergy) + abs(segment.releaseEnergy) + abs(segment.separationAdmission) + abs(segment.separationRelease)
            }
        }
        let balance = kineticEnergy(world) - kinetic0 + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0 + dissipation
        return (balance - input, input, scale, balance, kinds)
    }
    let coarse = try run(substeps: 8)
    let fine = try run(substeps: 16)
    let expectedKinds = ["admitted->excluded", "excluded->deferred", "deferred->excluded", "excluded->deferred", "deferred->admitted"]
    try expect(fine.kinds.map { String($0.split(separator: ":")[1]) } == expectedKinds && coarse.kinds.map { String($0.split(separator: ":")[1]) } == expectedKinds,
               "transition sequence: \(coarse.kinds) / \(fine.kinds)")
    let ratio = coarse.residual / fine.residual
    let extrapolated = 2.0 * fine.residual - coarse.residual
    try expect(ratio >= 1.6 && ratio <= 2.4 && abs(extrapolated) <= 0.01 * fine.scale, "ledger residual must converge at first order: \(coarse.residual), \(fine.residual), ratio \(ratio), extrapolated \(extrapolated) of \(fine.scale)")
    try expect(abs(fine.balance) >= 10.0 * abs(fine.residual), "the ledger must not close without the transition inputs: balance \(fine.balance), residual \(fine.residual)")
    print("C9 transitions=\(fine.kinds) residual(8)=\(coarse.residual) residual(16)=\(fine.residual) ratio=\(ratio) extrapolated=\(extrapolated) inputs=\(fine.input) scale=\(fine.scale) balanceWithoutInputs=\(fine.balance)")
}

private func testC10OrderAtomicityAndRegression() throws {
    // (a) Commands of one frame in either order commit bitwise the same state and the same transitions, in the fixed order
    // body pairs, body-window pairs, ground pairs. (b) A failed piece leaves layers, pair tables, commands and transitions
    // unchanged. (c) All-normal layers commanded every frame are bitwise the default World with no transition.
    let window = KinematicWindow(radius: 0.005, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: 0.3, right: 0.4, bottom: 0.0, top: 0.1))])
    let configuration = WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: -0.1), windows: [window])
    func discs() throws -> [Kernel] {
        [try layerDisc(center: .zero, velocity: Vec2(x: 0.05, y: 0.0)), try layerDisc(center: Vec2(x: 0.1, y: 0.0)), try layerDisc(center: Vec2(x: 0.2, y: 0.0))]
    }
    func ordered(_ reverse: Bool) throws -> (hash: String, transitions: [WorldPairTransition]) {
        var world = try World(bodies: try discs(), configuration: configuration)
        _ = world.step(gravity: .zero)
        if reverse {
            world.setRemoving(true, body: 1)
            world.setLayer(.back, body: 2)
            world.setLayer(.front, body: 0)
        } else {
            world.setLayer(.front, body: 0)
            world.setLayer(.back, body: 2)
            world.setRemoving(true, body: 1)
        }
        let r = world.step(gravity: .zero)
        try expect(r.stopReason.isSuccess, "order: \(r.stopReason)")
        for _ in 0..<3 { _ = world.step(gravity: .zero) }
        return (stateHash(world) + "\(world.layers)\(world.pairFilter.removing)", world.pairFilter.transitions)
    }
    let forward = try ordered(false)
    let backward = try ordered(true)
    let expected: [WorldPairKey] = [.bodies(0, 1), .bodies(0, 2), .bodies(1, 2), .external(body: 0, external: 0), .external(body: 2, external: 0), .ground(body: 1)]
    try expect(forward.hash == backward.hash && forward.transitions == backward.transitions && forward.transitions.map(\.pair) == expected
               && forward.transitions.allSatisfy { $0.to == .excluded && $0.from == .admitted },
               "command order must not matter and transitions must follow the fixed order: \(forward.transitions.map(\.pair))")
    // (b)
    let thickness = 1e-3
    let rail0 = (0...4).map { Vec2(x: Double($0) * 0.01 / 4.0, y: 0.0) }
    let strip = try stripKernel(rail0: rail0, rail1: rail0.map { $0 + Vec2(x: 0.0, y: thickness) })
    let gap = 0.5 * hContact
    let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: 1.5))
    let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: thickness + gap, y1: thickness + gap + 0.01, velocity: Vec2(x: 0.0, y: -1.5))
    var failing = try World(bodies: [strip, try layerDisc(center: Vec2(x: 0.5, y: 0.0))], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [lower, upper], inputHoldMode: true))
    failing.setLayer(.back, body: 1)
    let before = stateSnapshot(failing)
    let result = failing.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(!result.stopReason.isSuccess && stateSnapshot(failing) == before && failing.layers == [.normal, .normal] && failing.pairFilter.pendingLayers == [nil, .back]
               && failing.pairFilter.transitions.isEmpty && failing.pairState(0, 1) == .admitted,
               "a failed piece must leave layers, pairs and commands unchanged: \(result.stopReason) \(failing.layers)")
    // (c)
    func contact(explicit: Bool) throws -> (hash: String, transitions: Int, rows: Int) {
        let bodies = [try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0)), try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0))]
        var world = explicit ? try World(bodies: bodies, configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: -0.021)), layers: [.normal, .normal]) : try World(bodies: bodies, configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: -0.021)))
        var rows = 0
        for _ in 0..<30 {
            if explicit {
                world.setLayer(.normal, body: 0)
                world.setLayer(.normal, body: 1)
                world.setRemoving(false, body: 0)
            }
            let r = world.step(gravity: Vec2(x: 0.0, y: -gStandard))
            try expect(r.stopReason.isSuccess, "regression: \(r.stopReason)")
            rows = max(rows, r.segments.map(\.crossRows).max()!)
        }
        return (stateHash(world), world.pairFilter.transitions.count, rows)
    }
    let plain = try contact(explicit: false)
    let explicit = try contact(explicit: true)
    try expect(plain.hash == explicit.hash && plain.transitions == 0 && explicit.transitions == 0 && plain.rows > 0, "all-normal commands must be bitwise the default World: \(plain) \(explicit)")
    print("C10 order: transitions=\(forward.transitions.map { "\($0.pair)" }) orderIndependent=true | failed: reason=\(result.stopReason) unchanged=true pending=\(failing.pairFilter.pendingLayers) | regression: bitwise=true crossRows=\(plain.rows) hash=\(plain.hash)")
}

private func testC11RemovingFilter() throws {
    // 1.x isRemoving: the body leaves its body pairs, the ground and the polylines but keeps its windows. (a) body pair,
    // ground and window.
    let window = KinematicWindow(radius: 0.005, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: 0.1, right: 0.2, bottom: 0.05, top: 0.15))])
    let a = try layerDisc(center: Vec2(x: 0.0, y: 0.1), velocity: Vec2(x: 0.3, y: 0.0))
    let b = try layerDisc(center: Vec2(x: 0.045, y: 0.1))
    var world = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.078), windows: [window]))
    world.setRemoving(true, body: 0)
    var externalRows = 0
    var externalGap = Double.infinity
    for frame in 0..<60 {
        let r = world.step(gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.allSatisfy { $0.crossRows == 0 && $0.groundRows == 0 }, "removing frame \(frame): \(r.stopReason)")
        if frame == 0 {
            try expect(r.segments[0].pairTransitions.map(\.pair) == [.bodies(0, 1), .ground(body: 0)] && world.pairState(body: 0, external: 0) == .admitted,
                       "removing leaves the body pair and the ground, not the window: \(r.segments[0].pairTransitions)")
        }
        externalRows = max(externalRows, r.segments.map(\.externalRows).max()!)
        externalGap = min(externalGap, r.segments.compactMap(\.minimumExternalGap).min() ?? .infinity)
    }
    let right = world.bodies[0].kernel.state.positions.map(\.x).max()!
    try expect(externalRows > 0 && externalGap > 0.0 && right < 0.1, "the removing disc must still be stopped by its window: rows \(externalRows), gap \(externalGap), right \(right)")
    // (b) Polylines: a removing disc alone (so the island has no body pair) runs at 0.3 m/s into a static rectangle
    // polyline and passes through it without rows or failures (its CCD and seed skip the polyline); at frame 24, wholly
    // inside the rectangle, it stops being removed: the pair goes excluded -> deferred with bodyInsideObstacle, stays
    // without rows while the disc leaves the rectangle and is admitted once strictly legal.
    let wall = movingRectangle(x0: 0.03, x1: 0.10, y0: -0.05, y1: 0.05, velocity: .zero)
    var through = try World(bodies: [try layerDisc(center: .zero, velocity: Vec2(x: 0.3, y: 0.0))], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall]))
    through.setRemoving(true, body: 0)
    var polylineAdmittedAt: Int?
    var deferredFrames = 0
    for frame in 0..<72 {
        if frame == 24 {
            let xs = through.bodies[0].kernel.state.positions.map(\.x)
            try expect(xs.min()! > 0.03 && xs.max()! < 0.10 && through.pairState(body: 0, external: 0) == .excluded, "polyline: the removing disc must be wholly inside the rectangle at frame 24: \(xs.min()!) to \(xs.max()!)")
            through.setRemoving(false, body: 0)
        }
        let t0 = through.time
        let r = through.step(gravity: .zero)
        try expect(r.stopReason.isSuccess, "polyline frame \(frame): \(r.stopReason)")
        if frame == 0 {
            try expect(r.segments[0].pairTransitions.map(\.pair) == [.external(body: 0, external: 0)] && r.segments[0].pairTransitions[0].to == .excluded, "polyline: removing must exclude the polyline: \(r.segments[0].pairTransitions)")
        }
        if frame == 24 {
            try expect(r.segments[0].pairTransitions == [WorldPairTransition(time: t0, pair: .external(body: 0, external: 0), from: .excluded, to: .deferred, block: .bodyInsideObstacle, switchedEnergy: 0.0, separationSwitched: 0.0)],
                       "polyline: un-removing inside the rectangle must defer the pair with bodyInsideObstacle: \(r.segments[0].pairTransitions)")
        }
        if polylineAdmittedAt == nil {
            if r.segments.contains(where: { !$0.pairAdmissions.isEmpty }) {
                polylineAdmittedAt = frame
            } else {
                try expect(r.segments.allSatisfy { $0.externalRows == 0 && $0.outer.allSatisfy { $0.externalRows == 0 } }, "polyline frame \(frame): no rows before the admission")
                if frame >= 24 { deferredFrames += 1 }
            }
        }
    }
    let throughLeft = through.bodies[0].kernel.state.positions.map(\.x).min()!
    try expect(polylineAdmittedAt != nil && throughLeft > 0.10 && through.pairState(body: 0, external: 0) == .admitted && centroidVelocity(through.bodies[0].kernel.state).x > 0.29,
               "polyline: the disc must pass through and be admitted once outside: \(String(describing: polylineAdmittedAt)), left \(throughLeft)")
    // (c) Ground re-admission inside the barrier range: a disc at rest 0.5 h above the ground, zero gravity, is removing for
    // one piece (admitted -> excluded, release -E_ground(x0)), then not: the next piece start defers and admits the ground
    // pair and books E_ground(x0) > 0; the barrier then pushes the disc up with no more than that energy.
    var hovering = try World(bodies: [try layerDisc(center: Vec2(x: 0.0, y: 0.02 + 0.5 * hContact))], configuration: WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0)))
    let groundEnergy0 = hovering.groundPairEnergy(0, positions: hovering.bodies.map(\.kernel.state.positions))
    hovering.setRemoving(true, body: 0)
    let removed = hovering.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(removed.stopReason.isSuccess && removed.segments[0].releaseEnergy == -groundEnergy0 && groundEnergy0 > 0.0, "ground: release \(removed.segments[0].releaseEnergy) vs \(-groundEnergy0)")
    let x1 = hovering.bodies.map(\.kernel.state.positions)
    let groundEnergy1 = hovering.groundPairEnergy(0, positions: x1)
    let t1 = hovering.time
    hovering.setRemoving(false, body: 0)
    var groundBooked = 0.0
    for piece in 0..<48 {
        let r = hovering.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess, "ground re-admission piece \(piece): \(r.stopReason)")
        if piece == 0 {
            try expect(r.segments[0].pairTransitions == [
                WorldPairTransition(time: t1, pair: .ground(body: 0), from: .excluded, to: .deferred, block: nil, switchedEnergy: 0.0, separationSwitched: 0.0),
                WorldPairTransition(time: t1, pair: .ground(body: 0), from: .deferred, to: .admitted, block: nil, switchedEnergy: groundEnergy1, separationSwitched: 0.0),
            ] && r.segments[0].admissionEnergy == groundEnergy1 && groundEnergy1 > 0.0, "ground: re-admission must book E_ground(x0) = \(groundEnergy1): \(r.segments[0].pairTransitions) \(r.segments[0].admissionEnergy)")
        }
        groundBooked += r.segments.reduce(0.0) { $0 + $1.admissionEnergy + $1.releaseEnergy }
    }
    let hoverStored = hovering.storedEnergy(positions: hovering.bodies.map(\.kernel.state.positions))
    let hoverKinetic = kineticEnergy(hovering)
    try expect(groundBooked == groundEnergy1 && hoverKinetic + hoverStored <= groundEnergy1 && centroidVelocity(hovering.bodies[0].kernel.state).y > 0.0
               && hovering.bodies[0].kernel.state.positions.map(\.y).min()! > 0.0,
               "ground: pushed up with no more than E_ground(x0): booked \(groundBooked), KE \(hoverKinetic) + stored \(hoverStored)")
    print("C11 transitions=\(world.pairFilter.transitions.map { "\($0.pair)" }) passedThroughB=true groundOff=true windowRows=\(externalRows) windowGap=\(externalGap) right=\(right) | polyline: deferredFrames=\(deferredFrames) admittedAtFrame=\(polylineAdmittedAt!) left=\(throughLeft) | ground: E_ground(x0)=\(groundEnergy1) endKE=\(hoverKinetic) endStored=\(hoverStored)")
}

private func testC12SeparationEnergyPrecondition() throws {
    // Design CD1 precondition: two round normal bodies with the 1.x standard inertial mass overlapping 30 % of the normal
    // net area store E_sep <= (1/2) M_A (0.7 m/s)^2, so no separation can exceed the CD1 centroid bound; the design values
    // 7.2e-3, 9.6e-3, 2.3e-2 J at 30, 40, 95 % hold within 2 %.
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/round-standard-mass.json"))) as! [String: Any]
    let inertial = (json["inertial_mass_kg"] as! NSNumber).doubleValue
    let normalArea = (json["normal_net_area_m2"] as! NSNumber).doubleValue
    let asset = try loadAsset("round")
    let a = try assetKernel(asset, totalMass: inertial)
    let massA = a.state.inverseMasses.reduce(0.0) { $0 + 1.0 / $1 }
    var values: [Double] = []
    for share in [0.3, 0.4, 0.95] {
        let s = overlapOffset(share * normalArea, a: a, b: a, range: 0.4)
        let world = try World(bodies: [a, translated(a, by: Vec2(x: s, y: 0.0))], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
        values.append(world.separationEnergy(0, 1, positions: world.bodies.map(\.kernel.state.positions)))
    }
    let bound = 0.5 * massA * 0.7 * 0.7
    let design = [7.2e-3, 9.6e-3, 2.3e-2]
    try expect(values[0] <= bound, "E_sep at 30 % must not exceed (1/2) M_A (0.7 m/s)^2: \(values[0]) vs \(bound)")
    try expect(zip(values, design).allSatisfy { abs($0 - $1) <= 0.02 * $1 }, "E_sep must match the design values: \(values)")
    print("C12 M_A=\(massA) A_normal=\(normalArea) E_sep(30%,40%,95%)=\(values) bound=\(bound) margin=\(bound - values[0]) speedBound=\(sqrt(2.0 * values[0] / massA))")
}

// MARK: Phase 3 D1 single-cell gas gates GS1a-GS14 (WorldGas.swift and the World hooks)

private struct GasFixture {
    let asset: ProbeAsset
    let registration: WorldGasRegistration
    let inertial: Double
    let weight: Double
    let ratio: Double
    let airDrag: Double
}

/// A real asset with its phase-2 1.x standard-state mass file (inertial mass on the latex shares, weight / inertia, 270 drag)
/// and the P3-D1 gas registration of the same `.balloonmesh`.
private func gasFixture(_ shape: String = "round", assets: URL = Paths.assets) throws -> GasFixture {
    let url = Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/\(shape)-standard-mass.json")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    func number(_ key: String) -> Double { (json[key] as! NSNumber).doubleValue }
    return GasFixture(
        asset: try loadAsset(shape, from: assets),
        registration: try WorldGasRegistration.load(url: assets.appendingPathComponent("\(shape).balloonmesh")),
        inertial: number("inertial_mass_kg"), weight: number("weight_mass_kg"), ratio: number("weight_to_inertia_ratio"),
        airDrag: 0.5 * number("default_air_density_kg_m3") * 0.47 * number("normal_net_area_m2")
    )
}

private func gasKernel(_ f: GasFixture, frame: AssetFrame, velocities: [Vec2]?, drag: Bool) throws -> Kernel {
    var kernel = try assetKernel(f.asset, positions: f.asset.materialPositions(for: frame), totalMass: f.inertial, airDrag: drag ? f.airDrag : 0.0)
    if let velocities { kernel.state.velocities = velocities }
    kernel.setFill(frame == .deflated ? 0.0 : (frame == .normal ? 0.5 : 1.0))
    // The Kernel builds its inflation reference at fill 0.5 (a no-op there); refresh it for the start fill.
    kernel.updateActiveInflationReference()
    return kernel
}

private func gasWorld(
    _ f: GasFixture, frame: AssetFrame = .normal, velocities: [Vec2]? = nil, drag: Bool = true, register: Bool = true, tied: Bool = true,
    molePath: Bool = false, settings: WorldGasSettings = WorldGasSettings(), configuration: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270)
) throws -> World {
    var world = try World(bodies: [try gasKernel(f, frame: frame, velocities: velocities, drag: drag)], configuration: configuration, weightRatios: [f.ratio])
    world.setGasSettings(settings)
    if register { world.registerGas(body: 0, registration: f.registration, tied: tied, molePath: molePath) }
    return world
}

/// A non-uniform velocity field: translation plus a spin about the centroid and a radial part.
private func gasSwirl(_ positions: [Vec2], translation: Vec2 = Vec2(x: 0.3, y: -0.1), spin: Double = 2.0, radial: Double = 0.5) -> [Vec2] {
    let c = positions.reduce(Vec2.zero, +) / Double(positions.count)
    return positions.map { p in let r = p - c; return translation + Vec2(x: -r.y, y: r.x) * spin + r * radial }
}

private func kineticNow(_ world: World) -> Double {
    world.bodies.reduce(0.0) { total, body in
        let s = body.kernel.state
        return total + zip(s.velocities, s.inverseMasses).reduce(0.0) { $0 + ($1.1 > 0.0 ? 0.5 * $1.0.lengthSquared / $1.1 : 0.0) }
    }
}

private func momentumNow(_ world: World) -> Vec2 {
    let s = world.bodies[0].kernel.state
    return zip(s.velocities, s.inverseMasses).reduce(Vec2.zero) { $0 + ($1.1 > 0.0 ? $1.0 / $1.1 : .zero) }
}

private func massBits(_ world: World) -> [UInt64] { world.bodies[0].kernel.state.inverseMasses.map(\.bitPattern) }

private let gasGravity = Vec2(x: 0.0, y: -9.80665)

private func testGS1aGasBypass() throws {
    // Design GS1a: a registered gas body without any gas input keeps its committed fill and masses; every committed state,
    // every ledger row and the gravity factor are bitwise those of the same World without gas (normal and deflated, with
    // gravity, drag, tau, a swirl and a P3-B grab). A switched-on automatic inflation at the standard moles adds nothing
    // and is switched off (1.x), so the body stays bypassed.
    let f = try gasFixture()
    var lines: [String] = []
    for frame in [AssetFrame.normal, .deflated] {
        let v = gasSwirl(f.asset.materialPositions(for: frame))
        var plain = try gasWorld(f, frame: frame, velocities: v, register: false)
        var gas = try gasWorld(f, frame: frame, velocities: v)
        let point = f.asset.materialPositions(for: frame)[f.asset.rings[0].indices[0]]
        for world in [0, 1] {
            let kernel = world == 0 ? plain.bodies[0].kernel : gas.bodies[0].kernel
            let anchor = HandAnchor.grab(kernel: kernel, point: point, gravity: 9.80665)
            if world == 0 { plain.beginHand(.grab, anchor, body: 0) } else { gas.beginHand(.grab, anchor, body: 0) }
        }
        if frame == .normal { gas.gasAutoInflate(true, body: 0) }
        let n0 = gas.gas.cell(0)!.moles
        for k in 0..<10 {
            plain.moveHand(.grab, to: point + Vec2(x: 0.002 * Double(k + 1), y: 0.0), body: 0)
            gas.moveHand(.grab, to: point + Vec2(x: 0.002 * Double(k + 1), y: 0.0), body: 0)
            let a = plain.step(dt: frameDt, substeps: 2, gravity: gasGravity)
            let b = gas.step(dt: frameDt, substeps: 2, gravity: gasGravity)
            try expect(a.stopReason.isSuccess && a.stopReason == b.stopReason && a.segments.count == b.segments.count, "\(frame) frame \(k): stop \(a.stopReason) vs \(b.stopReason)")
            try expect(stateSnapshot(plain) == stateSnapshot(gas) && massBits(plain) == massBits(gas), "\(frame) frame \(k): the bypassed gas body must commit the same state bitwise")
            for (sa, sb) in zip(a.segments, b.segments) {
                let rowsA = [sa.gasInputWork, sa.handWork, sa.handDissipation, sa.dragDissipation, sa.materialDissipation, sa.externalWork].map(\.bitPattern)
                let rowsB = [sb.gasInputWork, sb.handWork, sb.handDissipation, sb.dragDissipation, sb.materialDissipation, sb.externalWork].map(\.bitPattern)
                try expect(rowsA == rowsB && sa.gas == nil, "\(frame) frame \(k): ledger rows must be bitwise equal")
                guard let record = sb.gas, let reading = record.readings.first else { throw TestFailure.assertion("the gas World records a gas row") }
                try expect(record.massAccretionLoss == 0.0 && record.massOutflowKinetic == 0.0 && record.gasInputWork == 0.0 && reading.input.total == 0.0 && reading.moles == n0,
                           "\(frame) frame \(k): bypass books nothing: \(record.massAccretionLoss) \(record.gasInputWork) n \(reading.moles)")
            }
            try expect(gas.weightRatio(body: 0) == plain.bodies[0].weightRatio, "the bypass keeps the body's gravity factor")
        }
        try expect(!gas.gas.cell(0)!.onMolePath && !gas.gas.cell(0)!.autoInflating, "\(frame): still bypassed, automatic inflation switched off at the standard moles")
        lines.append("\(frame): n=\(n0) fill=\(gas.bodies[0].kernel.fill) frames=10")
    }
    print("GS1a bypassBitwise=true \(lines.joined(separator: " "))")
}

private func testGS1bGasMolePath() throws {
    // Design GS1b: the same body forced onto the n and Phi path with n = N(fill) and no input: fill Phi(N(0.5)), the masses
    // M(n) and the weight ratio W/M rebuilt from n match the phase-2 construction to rounding, and the end state after 10
    // frames differs from the bypass by at most 1e-12 relative to the body size.
    let f = try gasFixture()
    let v = gasSwirl(f.asset.materialPositions(for: .normal))
    var plain = try gasWorld(f, velocities: v, register: false)
    var gas = try gasWorld(f, velocities: v, molePath: true)
    for _ in 0..<10 {
        _ = plain.step(dt: frameDt, substeps: 2, gravity: gasGravity)
        let result = gas.step(dt: frameDt, substeps: 2, gravity: gasGravity)
        try expect(result.stopReason.isSuccess, "mole path step: \(result.stopReason)")
    }
    let size = sqrt(Geometry.netArea(positions: plain.bodies[0].kernel.state.positions, rings: plain.bodies[0].kernel.reference.rings))
    let difference = maxDistance(plain.bodies[0].kernel.state.positions, gas.bodies[0].kernel.state.positions) / size
    let massDifference = zip(plain.bodies[0].kernel.state.inverseMasses, gas.bodies[0].kernel.state.inverseMasses).reduce(0.0) { max($0, abs($1.0 - $1.1) / $1.0) }
    let cell = gas.gas.cell(0)!
    let ratioDifference = abs(gas.weightRatio(body: 0) - f.ratio) / abs(f.ratio)
    let fillDifference = abs(gas.bodies[0].kernel.fill - 0.5)
    try expect(cell.onMolePath && cell.moles == cell.standardMoles, "n = N(0.5) = n_std: \(cell.moles) vs \(cell.standardMoles)")
    try expect(difference <= 1e-12 && massDifference <= 1e-14 && ratioDifference <= 1e-14 && fillDifference <= 1e-15,
               "mole path vs bypass: position \(difference) mass \(massDifference) ratio \(ratioDifference) fill \(fillDifference)")
    print("GS1b positionRel=\(difference) massRel=\(massDifference) weightRatioRel=\(ratioDifference) fillDiff=\(fillDifference)")
}

private func testGS3GasConservation() throws {
    // Design GS3 (one cell): every committed piece adds exactly its prescribed input, the committed totals close to the
    // moles (1e-12 relative), every command's scheduled amount enters in full, and the same command sequence with 1 and 4
    // substeps ends with the same moles (the input is a function of time, not of the pieces).
    let f = try gasFixture()
    var settings = WorldGasSettings()
    settings.skinLeakEnabled = true
    settings.nozzleLeakEnabled = true
    func run(substeps: Int) throws -> (moles: Double, scheduled: Double, commanded: Double, pieces: Int) {
        var world = try gasWorld(f, drag: true, settings: settings)
        var scheduled = 0.0, commanded = 0.0, pieces = 0
        let p = settings.ambientPressure, rt = settings.rt
        for frame in 0..<72 {
            switch frame {
            case 0: world.gasInflateOnce(body: 0); commanded += p * settings.singleInflateVolume / rt
            case 4: world.gasDeflateOnce(body: 0); commanded -= p * settings.singleDeflateVolume / rt
            case 8:
                let before = world.gas.cell(0)!.moles + world.gas.channels[0].remaining(after: world.inputTime)
                world.gasRamp(body: 0, to: .maximum)
                commanded += world.gas.cell(0)!.limitMoles - before
            case 40: world.gasHold(1, body: 0)
            case 44: world.gasHold(-1, body: 0)
            case 50: world.gasHold(nil, body: 0)
            default: break
            }
            var n = world.gas.cell(0)!.moles
            let result = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
            try expect(result.stopReason.isSuccess, "conservation run \(substeps): \(result.stopReason)")
            for segment in result.segments {
                guard let reading = segment.gas?.readings.first else { throw TestFailure.assertion("gas reading missing") }
                try expect(reading.moles == n + reading.input.total && reading.input.total == reading.input.scheduled + reading.input.automatic
                           + reading.input.hold + reading.input.skinLeak + reading.input.nozzleLeak + reading.input.recovery,
                           "piece input must be the sum of its sources and the moles must add it exactly")
                n = reading.moles
                scheduled += reading.input.scheduled
                pieces += 1
            }
        }
        let cell = world.gas.cell(0)!
        let drift = abs(cell.moles - (cell.initialMoles + cell.totalInput - cell.totalOutput)) / cell.standardMoles
        try expect(drift <= 1e-12, "committed totals must close: \(drift)")
        try expect(world.gas.channels[0].isEmpty, "every command has elapsed and been pruned")
        return (cell.moles, scheduled, commanded, pieces)
    }
    let one = try run(substeps: 1), four = try run(substeps: 4)
    let nStd = f.registration.standardMoles
    try expect(abs(one.scheduled - one.commanded) <= 1e-12 * nStd && abs(four.scheduled - four.commanded) <= 1e-12 * nStd,
               "scheduled input equals the commanded amounts: \(one.scheduled) \(four.scheduled) vs \(one.commanded)")
    try expect(abs(one.moles - four.moles) <= 1e-12 * nStd, "the moles must not depend on the pieces: \(one.moles) vs \(four.moles)")
    print("GS3 pieces=\(one.pieces)/\(four.pieces) commanded=\(one.commanded) scheduled1=\(one.scheduled) scheduled4=\(four.scheduled) moles1=\(one.moles) moles4=\(four.moles)")
}

/// Gas registration of a synthetic fan disc (16-gon of `radius`, one blob chamber of all vertices, 1.x lambda_std, no
/// throat; deflated and max keyframes the circle scaled by `scales`) whose latex mass is the fan's particle mass, so the
/// gas body keeps the fan's inertia.
private func fanGasRegistration(radius: Double, count: Int, mass: Double, scales: (deflated: Double, max: Double) = (0.5, 1.3)) throws -> WorldGasRegistration {
    func frame(_ s: Double) -> [GasMeshFile.Point] { circle(center: .zero, radius: radius * s, count: count).map { GasMeshFile.Point(x: $0.x, y: $0.y) } }
    let file = GasMeshFile(
        shape: "fan", vertexCount: count, loops: [GasMeshFile.Loop(start: 0, count: count)],
        keyframes: GasMeshFile.Keyframes(deflated: frame(scales.deflated), standard: frame(1.0), max: frame(scales.max)),
        chambers: [GasMeshFile.Chamber(name: "c0", kind: "blob", vertexIDs: Array(0..<count), lambdaStd: 4.354285714285713, thicknessScale: nil, maxLambdaFraction: nil)],
        throats: []
    )
    let r = try WorldGasRegistration.make(file: file)
    let content = r.masses(moles: r.standardMoles, fill: 0.5, molarMass: WorldGasConstants.molarMassAir, ambientDensity: WorldGasConstants.standardAirDensity).inertial - r.latexMass
    return WorldGasRegistration(shape: r.shape, regions: r.regions, chamberIndex: r.chamberIndex, response: r.response, limitMoles1x: r.limitMoles1x,
                                latexMass: mass * Double(count + 1) - content)
}

private func testGS5GasSplitConsistency() throws {
    // Design GS5 on the rate channel (W41 protocol on the soft inflating fan of W41, registered as a gas body whose latex
    // mass keeps the fan's inertia at n_std): one frame of a toMax ramp (0.5 s, so the frame gets 1/60 of n_max - n_std) with
    // the 64-substep solution as reference: the moles of the frame are the same for every split; the end positions of 1, 2,
    // 4, 8 substeps converge to first order (adjacent ratios 1.6-2.4) and the booked gas input work converges; under the
    // zero-order hold (the frame's input enters the first piece) the adjacent ratios stay < 1.3. The round (stiff cavity
    // row, omega h not small) is reported, not gated, as W41 notes for inertia-dominated fixtures.
    func distance(_ a: [Vec2], _ b: [Vec2]) -> Double { sqrt(zip(a, b).reduce(0.0) { $0 + ($1.0 - $1.1).lengthSquared }) }
    let fan = try fanGasRegistration(radius: 0.005, count: 16, mass: 1e-3)
    let round = try gasFixture()
    func run(_ label: String, substeps: Int, hold: Bool) throws -> (positions: [Vec2], moles: Double, work: Double) {
        var world: World
        if label == "fan" {
            world = try World(bodies: [try inflatingFan()], configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: hold))
            world.registerGas(body: 0, registration: fan, molePath: true)
        } else {
            world = try gasWorld(round, drag: true, molePath: true, configuration: WorldConfiguration(boundaryDrag: .decision270, inputHoldMode: hold))
        }
        world.gasRamp(body: 0, to: .maximum)
        let result = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(result.stopReason.isSuccess && result.splits == 0, "\(label) split run \(substeps): \(result.stopReason)")
        return (world.bodies[0].kernel.state.positions, world.gas.cell(0)!.moles, result.segments.reduce(0.0) { $0 + $1.gasInputWork })
    }
    var report: [String] = []
    for label in ["fan", "round"] {
        var ramp: [Int: (positions: [Vec2], moles: Double, work: Double)] = [:]
        var hold: [Int: (positions: [Vec2], moles: Double, work: Double)] = [:]
        for k in [1, 2, 4, 8, 64] {
            ramp[k] = try run(label, substeps: k, hold: false)
            hold[k] = try run(label, substeps: k, hold: true)
        }
        let reference = ramp[64]!
        let rampErrors = [1, 2, 4, 8].map { distance(ramp[$0]!.positions, reference.positions) }
        let holdErrors = [1, 2, 4, 8].map { distance(hold[$0]!.positions, reference.positions) }
        let rampRatios = zip(rampErrors, rampErrors.dropFirst()).map { $0 / $1 }
        let holdRatios = zip(holdErrors, holdErrors.dropFirst()).map { $0 / $1 }
        let workErrors = [1, 2, 4, 8].map { abs(ramp[$0]!.work - reference.work) }
        let scale = label == "fan" ? fan.standardMoles : round.registration.standardMoles
        try expect([1, 2, 4, 8, 64].allSatisfy { abs(ramp[$0]!.moles - reference.moles) <= 1e-13 * scale && abs(hold[$0]!.moles - reference.moles) <= 1e-13 * scale },
                   "\(label): the frame's moles do not depend on the split: \([1, 2, 4, 8, 64].map { ramp[$0]!.moles })")
        if label == "fan" {
            try expect(rampRatios.allSatisfy { $0 >= 1.6 && $0 <= 2.4 }, "fan: ramp split must converge to first order: errors \(rampErrors) ratios \(rampRatios)")
            try expect(holdRatios.allSatisfy { $0 < 1.3 }, "fan: the zero-order hold must not converge to the ramp: errors \(holdErrors) ratios \(holdRatios)")
            try expect(zip(workErrors, workErrors.dropFirst()).allSatisfy { $0.1 < $0.0 }, "fan: gas input work must converge with the split: \(workErrors) reference \(reference.work)")
        }
        report.append("\(label): rampErrors=\(rampErrors) rampRatios=\(rampRatios) holdErrors=\(holdErrors) holdRatios=\(holdRatios) workErrors=\(workErrors) work64=\(reference.work)")
    }
    print("GS5 " + report.joined(separator: " | "))
}

private struct Oracle1xRegion: Decodable {
    let name: String
    let isThroat: Bool
    let standardArea: Double
    let deflatedArea: Double
    let lambdaStd: Double
    let perimeter0: Double
    let thicknessScale: Double
    let volumeCoefficient: Double
    let tube: Bool
    let standardVolume: Double
}

private struct Oracle1xShape: Decodable {
    let shape: String
    let regions: [Oracle1xRegion]
    let standardMoles: Double
    let maxMoles: Double
}

private struct Oracle1xCycleRecord: Decodable {
    let frame: Int
    let moles: Double
    let fillRatio: Double
    let pressureDeltaPa: Double
    let referencePressureDeltaPa: Double
    let tied: Bool
}

private let gasOracleDirectory = Paths.prototype.appendingPathComponent("phase3-p3d1-gas-2026-09-24/oracle")
private let gasShapes = ["round", "heart", "notes", "treble", "bunny", "rabbit-cookie"]

private func testGS6GasRegistration() throws {
    // Design GS6 on the World side: the P3-D1 port of the 1.x construction (regions, lambda_std with the nozzle
    // re-derivation, A_defl, l0 without closing chords, thickness, volume coefficient, V_std) equals the 1.x values the
    // oracle read from MeshInstantiation.makeBalloon after GasNetwork.init (registration-1x.json, 1e-12 relative) for the six
    // single-chamber shapes; Phi(N(f)) returns f (1e-12) on 11 fills; the cell target curve (all loops) equals the Kernel
    // area goal of the same asset on 5 fills (1e-12, the inflation reference interpolates the same keyframes); donut (six
    // chambers) is refused.
    // SSF-Q67 re-anchor: the same gate on the SSF-Q67 assets (Paths.q67Assets, second line "GS6-Q67"); the registration
    // constants only read the standard key frame, so the oracle values hold unchanged; in addition the pressure table A~
    // (P3ChamberResponse.stretchArea, the chamber area without the Q67 neck term) equals the chamber area bitwise on
    // f <= 0.5 and differs above it, lambda(1) = sqrt(A~(1) / A_defl) is within 5e-4 of the Q68 fraction times lambda_max and below the
    // hardening clamp, and no kink fill lies in (0.5, 1) (the fuller structural gate LF0c is ssf-q67-2026-09-25/lf0c).
    try gs6Registration(assets: Paths.assets, label: "GS6")
    try gs6Registration(assets: Paths.q67Assets, label: "GS6-Q67")
}

private func gs6Registration(assets: URL, label: String) throws {
    let q67 = label != "GS6"
    let oracle = try JSONDecoder().decode([Oracle1xShape].self, from: Data(contentsOf: gasOracleDirectory.appendingPathComponent("registration-1x.json")))
    var worstConstant = 0.0, worstInverse = 0.0, worstGoal = 0.0
    var worstLowStretch = 0.0, worstLambda1 = 0.0, minHighStretchDifference = Double.infinity, maxLambda1 = 0.0
    var interiorKinks = 0
    for shape in gasShapes {
        let registration = try WorldGasRegistration.load(url: assets.appendingPathComponent("\(shape).balloonmesh"))
        if q67 {
            let r = registration.response
            for k in 0...32 {
                let f = 0.5 * Double(k) / 32.0
                worstLowStretch = max(worstLowStretch, abs(r.stretchArea.area(at: f) - r.chamberArea.area(at: f)))
            }
            for k in 1...8 {
                let f = 0.5 + 0.5 * Double(k) / 8.0
                minHighStretchDifference = min(minHighStretchDifference, (r.chamberArea.area(at: f) - r.stretchArea.area(at: f)) / r.chamberArea.area(at: f))
            }
            let lambda1 = r.lambda(fill: 1.0)
            maxLambda1 = max(maxLambda1, lambda1)
            worstLambda1 = max(worstLambda1, abs(lambda1 / (Paths.q67LambdaFraction * r.law.lambdaMax) - 1.0))
            try expect(lambda1 < r.law.clampLambda, "\(shape): lambda(1) \(lambda1) must stay below the hardening clamp \(r.law.clampLambda)")
            interiorKinks += r.kinkFills().filter { $0 > 0.5 && $0 < 1.0 }.count
        }
        guard let reference = oracle.first(where: { $0.shape == shape }) else { throw TestFailure.assertion("oracle misses \(shape)") }
        try expect(registration.regions.map(\.name) == reference.regions.map(\.name), "\(shape): region order")
        for (mine, theirs) in zip(registration.regions, reference.regions) {
            let coefficient: Double
            switch mine.volumeModel {
            case let .blob(c): coefficient = c
            case .tube: coefficient = theirs.volumeCoefficient
            }
            let pairs = [(mine.standardArea, theirs.standardArea), (mine.deflatedArea, theirs.deflatedArea), (mine.lambdaStd, theirs.lambdaStd),
                         (mine.perimeter0, theirs.perimeter0), (mine.thicknessScale, theirs.thicknessScale), (coefficient, theirs.volumeCoefficient),
                         (mine.volume(fill: 0.5), theirs.standardVolume)]
            for (a, b) in pairs { worstConstant = max(worstConstant, abs(a - b) / max(abs(b), 1e-300)) }
            try expect(mine.isThroat == theirs.isThroat, "\(shape)/\(mine.name): kind")
        }
        let map = P3FillMap(response: registration.response, softness: 50.0, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0.0)
        for k in 0...10 {
            let fill = Double(k) / 10.0
            worstInverse = max(worstInverse, abs(map.fill(forMoles: map.moles(atFill: fill)) - fill))
        }
        if shape == "round" || shape == "notes" {
            var kernel = try gasKernel(try gasFixture(shape, assets: assets), frame: .normal, velocities: nil, drag: false)
            for fill in [0.0, 0.25, 0.5, 0.75, 1.0] {
                kernel.setFill(fill)
                worstGoal = max(worstGoal, abs(kernel.areaGoal - registration.response.targetArea.area(at: fill)) / kernel.areaGoal)
            }
        }
    }
    // Reported, not gated (README, deviations): the World drives the Kernel with f = Phi(n), so its target is A_goal(Phi(n)),
    // not the Hermite-blended g(n) of the P3-M map; the largest difference over the band [N(1)(1 - 2%), N(1)(1 + 2%)] and the
    // slope dA_goal(Phi(n))/dn just below N(1), both relative to A_goal(1) / N(1), for the round.
    let round = try WorldGasRegistration.load(url: assets.appendingPathComponent("round.balloonmesh"))
    let roundMap = P3FillMap(response: round.response, softness: 50.0, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0.0)
    let a1 = round.response.targetArea.area(at: 1.0), n1 = roundMap.limitMoles
    var bandDifference = 0.0
    for k in 0...400 {
        let n = n1 * (0.98 + 0.04 * Double(k) / 400.0)
        bandDifference = max(bandDifference, abs(roundMap.state(moles: n).targetArea - round.response.targetArea.area(at: roundMap.fill(forMoles: n))) / a1)
    }
    let below = n1 * (1.0 - 1e-7)
    let kinkSlope = (round.response.targetArea.area(at: roundMap.fill(forMoles: below)) - round.response.targetArea.area(at: roundMap.fill(forMoles: n1 * (1.0 - 2e-7)))) / (1e-7 * n1) * n1 / a1
    try expect(worstConstant <= 1e-12, "registration constants vs 1.x worst relative \(worstConstant)")
    try expect(worstInverse <= 1e-12, "Phi(N(f)) worst \(worstInverse)")
    try expect(worstGoal <= 1e-12, "cell target curve vs Kernel area goal worst relative \(worstGoal)")
    var refused = false
    do { _ = try WorldGasRegistration.load(url: assets.appendingPathComponent("donut.balloonmesh")) } catch WorldGasRegistrationError.multipleChambers(let count) { refused = count == 6 }
    try expect(refused, "a six-chamber asset must be refused (P3-D2)")
    if q67 {
        try expect(worstLowStretch == 0.0 && minHighStretchDifference > 0.0 && worstLambda1 <= 5e-4 && interiorKinks == 0,
                   "\(label): stretch table: f <= 0.5 bitwise \(worstLowStretch), above 0.5 smaller than the chamber area by at least \(minHighStretchDifference), lambda(1) rel \(worstLambda1), interior kinks \(interiorKinks)")
        print("\(label) constantsRel=\(worstConstant) inverse=\(worstInverse) areaGoalRel=\(worstGoal) donutRefused=\(refused) stretchLowMaxAbs=\(worstLowStretch) stretchHighMinRelBelowChamber=\(minHighStretchDifference) lambda1Rel=\(worstLambda1) lambda1Max=\(maxLambda1) interiorKinks=\(interiorKinks) INFO roundHermiteBandMaxRel=\(bandDifference) roundKinkSlopeRel=\(kinkSlope)")
    } else {
        print("GS6 constantsRel=\(worstConstant) inverse=\(worstInverse) areaGoalRel=\(worstGoal) donutRefused=\(refused) INFO roundHermiteBandMaxRel=\(bandDifference) roundKinkSlopeRel=\(kinkSlope)")
    }
}

private func testGS7GasFixedStandard() throws {
    // Design GS7 and C14 (one cell, standard air, s = 50): n_std = N(0.5) equals 1.x standardMolesPerChamber (1e-9), the
    // ported 1.x maxMolesPerChamber equals the oracle (1e-9) and n_max = N(1) is reported against it; the mass at (n_std,
    // f = 0.5) equals the phase-2 mass files (inertial and weight, 1e-12) for the six shapes; in a World, toStandard after
    // three deflations and toMax followed by toStandard in the same frame both end at the fixed n_std (1e-12, the ramps
    // count the scheduled moles) with fillRatio 1; at half the standard ambient pressure (density halved) toStandard from
    // the normal frame also ends at the same fixed n_std, and the same moles then fill a larger form (fill > 0.5).
    // SSF-Q67 re-anchor: the same gate on the SSF-Q67 assets (second line "GS7-Q67"); n_std, the 1.x limit definition and
    // the masses only read the standard key frame and the chamber fields, so the oracle and mass-file values hold; the
    // reported n_max/n_max1x and n_max/n_std change with the Q68 fraction and the Q67 neck volume.
    try gs7FixedStandard(assets: Paths.assets, label: "GS7")
    try gs7FixedStandard(assets: Paths.q67Assets, label: "GS7-Q67")
}

private func gs7FixedStandard(assets: URL, label: String) throws {
    let oracle = try JSONDecoder().decode([Oracle1xShape].self, from: Data(contentsOf: gasOracleDirectory.appendingPathComponent("registration-1x.json")))
    var worstStandard = 0.0, worstLimit1x = 0.0, worstMass = 0.0
    var limitRatios: [String] = []
    var nMaxOverStd: [String] = []
    for shape in gasShapes {
        let f = try gasFixture(shape, assets: assets)
        let reference = oracle.first { $0.shape == shape }!
        nMaxOverStd.append("\(shape)=\(String(format: "%.4f", f.registration.limitMoles / f.registration.standardMoles))")
        worstStandard = max(worstStandard, abs(f.registration.standardMoles - reference.standardMoles) / reference.standardMoles)
        worstLimit1x = max(worstLimit1x, abs(f.registration.limitMoles1x - reference.maxMoles) / reference.maxMoles)
        limitRatios.append("\(shape)=\(String(format: "%.5f", f.registration.limitMoles / reference.maxMoles))")
        let m = f.registration.masses(moles: f.registration.standardMoles, fill: 0.5, molarMass: WorldGasConstants.molarMassAir,
                                      ambientDensity: WorldGasConstants.standardAirDensity)
        worstMass = max(worstMass, abs(m.inertial - f.inertial) / f.inertial, abs(m.weight - f.weight) / abs(f.weight))
    }
    try expect(worstStandard <= 1e-9 && worstLimit1x <= 1e-9, "fixed moles vs 1.x: standard \(worstStandard) limit(1.x definition) \(worstLimit1x)")
    try expect(worstMass <= 1e-12, "mass at the standard state vs the phase-2 mass files: \(worstMass)")
    let f = try gasFixture(assets: assets)
    var world = try gasWorld(f, drag: true)
    for _ in 0..<3 { world.gasDeflateOnce(body: 0) }
    world.gasRamp(body: 0, to: .standard)
    for _ in 0..<61 { try expect(world.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "toStandard run") }
    let afterDeflation = world.gas.cell(0)!.moles
    world.gasRamp(body: 0, to: .maximum)
    world.gasRamp(body: 0, to: .standard)
    var ratio = 0.0
    for _ in 0..<61 {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "toMax then toStandard run")
        ratio = result.segments.last!.gas!.readings[0].standardRatio
    }
    let nStd = f.registration.standardMoles
    let final = world.gas.cell(0)!.moles
    try expect(abs(afterDeflation - nStd) <= 1e-12 * nStd && abs(final - nStd) <= 1e-12 * nStd && abs(ratio - 1.0) <= 1e-12,
               "toStandard must end at the fixed n_std: \(afterDeflation) \(final) vs \(nStd), fillRatio \(ratio)")
    var thin = WorldGasSettings()
    thin.ambientPressure = 0.5 * P3GasConstants.standardAtmosphere
    thin.ambientDensity = 0.5 * WorldGasConstants.standardAirDensity
    var low = try gasWorld(f, drag: true, settings: thin)
    let lowStart = low.gas.cell(0)!.moles
    low.gasRamp(body: 0, to: .standard)
    var lowReading: WorldGasReading?
    for _ in 0..<61 {
        let result = low.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "half-ambient toStandard run: \(result.stopReason)")
        lowReading = result.segments.last!.gas!.readings[0]
    }
    let lowFinal = low.gas.cell(0)!.moles
    try expect(lowStart < nStd && abs(lowFinal - nStd) <= 1e-12 * nStd && abs(lowReading!.standardRatio - 1.0) <= 1e-12 && lowReading!.fill > 0.5 && low.bodies[0].kernel.fill == lowReading!.fill,
               "half ambient: toStandard must end at the fixed n_std: start \(lowStart) end \(lowFinal) vs \(nStd), fill \(lowReading!.fill)")
    // The masses at the half ambient: C_a rho V added mass and rho V buoyancy with the settings' density (1.x updateMasses),
    // not the standard air density.
    let lowCell = low.gas.cell(0)!
    let lowMasses = f.registration.masses(moles: lowCell.moles, fill: lowCell.fill(moles: lowCell.moles), molarMass: WorldGasConstants.molarMassAir,
                                          ambientDensity: thin.ambientDensity)
    let standardAirMasses = f.registration.masses(moles: lowCell.moles, fill: lowCell.fill(moles: lowCell.moles), molarMass: WorldGasConstants.molarMassAir,
                                                  ambientDensity: WorldGasConstants.standardAirDensity)
    let lowMassRel = abs(lowCell.inertialMass - lowMasses.inertial) / lowMasses.inertial
    let lowKernelRel = abs(HandAnchor.inertialMass(low.bodies[0].kernel) - lowMasses.inertial) / lowMasses.inertial
    let lowRatioDiff = abs(low.weightRatio(body: 0) - lowMasses.weight / lowMasses.inertial)
    let ambientEffect = abs(standardAirMasses.weight / standardAirMasses.inertial - lowMasses.weight / lowMasses.inertial)
    try expect(lowMassRel <= 1e-14 && lowKernelRel <= 1e-12 && lowRatioDiff <= 1e-14 && ambientEffect > 1e-3,
               "half ambient masses: inertia \(lowCell.inertialMass) vs \(lowMasses.inertial) (Kernel \(lowKernelRel)), weight ratio \(low.weightRatio(body: 0)) vs \(lowMasses.weight / lowMasses.inertial) (standard air \(standardAirMasses.weight / standardAirMasses.inertial))")
    // Archive round trip (design D.2 restoreBalloon(fill:)): the snapshot fillRatio n/n_std restores the same moles of the
    // fixed n_std into a fresh World with the Kernel fill Phi(n); at the half ambient the same fillRatio 1 is the larger form.
    world.gasRamp(body: 0, to: .maximum)
    for _ in 0..<20 { try expect(world.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "partial toMax run") }
    var worstTrip = 0.0
    var trips: [String] = []
    for (label, source, settings) in [("standard", world, WorldGasSettings()), ("halfAmbient", low, thin)] {
        let cell = source.gas.cell(0)!
        let saved = source.gasReadings(inputs: [nil])[0].standardRatio
        var restored = try gasWorld(f, drag: true, register: false, settings: settings)
        restored.registerGas(body: 0, registration: f.registration, standardRatio: saved)
        let back = restored.gas.cell(0)!
        let reading = restored.gasReadings(inputs: [nil])[0]
        let trip = max(abs(back.moles - cell.moles) / nStd, abs(reading.standardRatio - saved), abs(restored.bodies[0].kernel.fill - cell.fill(moles: cell.moles)),
                       abs(restored.bodies[0].kernel.fill - source.bodies[0].kernel.fill))
        worstTrip = max(worstTrip, trip)
        try expect(back.onMolePath && trip <= 1e-12, "\(label) archive round trip: fillRatio \(saved) -> \(reading.standardRatio), n \(cell.moles) -> \(back.moles), fill \(source.bodies[0].kernel.fill) -> \(restored.bodies[0].kernel.fill)")
        trips.append("\(label)=\(saved)")
    }
    let extra = label == "GS7" ? "" : " nMax/nStd \(nMaxOverStd.joined(separator: " "))"
    print("\(label) standardRel=\(worstStandard) limit1xRel=\(worstLimit1x) massRel=\(worstMass) nMax/nMax1x \(limitRatios.joined(separator: " ")) afterDeflationRel=\(abs(afterDeflation - nStd) / nStd) finalRel=\(abs(final - nStd) / nStd) halfAmbient: start/nStd=\(lowStart / nStd) finalRel=\(abs(lowFinal - nStd) / nStd) fill=\(lowReading!.fill) massRel=\(lowMassRel) ratioDiff=\(lowRatioDiff) ambientEffectOnRatio=\(ambientEffect) roundTrip: fillRatio \(trips.joined(separator: " ")) worst=\(worstTrip)\(extra)")
}

private func testGS8GasInputWork() throws {
    // Decision 277 end-point rule with u = n: (i) the booked gasInputWork of a toMax piece equals (dE/dn)(x1; n1) (n1 - n0)
    // with the derivative taken independently as a central difference of World.storedEnergy at the fill Phi(n) (1e-5);
    // (ii) at the limit kink N(1) (f = 1 above it) a piece that ends at N(1) from below books the backward derivative (nonzero)
    // and one from above books 0; (iii) a piece inside the limit branch books exactly 0.
    let f = try gasFixture()
    var world = try gasWorld(f, drag: true, molePath: true)
    world.gasRamp(body: 0, to: .maximum)
    _ = world.step(dt: frameDt, substeps: 2, gravity: .zero)
    let before = world
    let result = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let booked = result.segments[0].gas!.gasInputWork
    let n0 = before.gas.cell(0)!.moles, n1 = world.gas.cell(0)!.moles
    let x1 = world.bodies[0].kernel.state.positions
    let cell = world.gas.cell(0)!
    let delta = 1e-3 * (n1 - n0)
    let central = (try storedAtFill(world, positions: x1, fill: cell.fill(moles: n1 + delta)) - storedAtFill(world, positions: x1, fill: cell.fill(moles: n1 - delta))) / (2.0 * delta) * (n1 - n0)
    let relative = abs(booked - central) / abs(central)
    try expect(relative <= 1e-5 && booked == result.segments[0].gasInputWork, "gasInputWork vs central difference of storedEnergy: \(booked) vs \(central) rel \(relative)")
    // (ii) Kink at N(1): bodies registered at fill 0.98 (below) and 1.0 (n = N(1)), synthetic pieces ending at N(1).
    let limit = f.registration.limitMoles
    var below = try gasWorld(f, drag: false, molePath: true)
    var probeKernel = below.bodies[0].kernel
    probeKernel.setFill(0.98)
    below = try World(bodies: [probeKernel], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [f.ratio])
    below.registerGas(body: 0, registration: f.registration, molePath: true)
    let nBelow = below.gas.cell(0)!.moles
    let x = below.bodies[0].kernel.state.positions
    let h = frameDt / 2.0
    let fromBelow = below.gasInputWork(x1: [x], h: h, inputs: [WorldGasPieceInput(total: limit - nBelow)])
    let step = 1e-6 * limit
    let cellBelow = below.gas.cell(0)!
    func energy(_ n: Double) throws -> Double { try storedAtFill(below, positions: x, fill: cellBelow.fill(moles: n)) }
    let backward = (try energy(limit) - energy(limit - step)) / step * (limit - nBelow)
    var above = try gasWorld(f, frame: .max, drag: false, molePath: true)
    let nTop = above.gas.cell(0)!.moles
    try expect(abs(nTop - limit) <= 1e-15 * limit, "a body registered at fill 1 holds N(1)")
    above.registerGas(body: 0, registration: f.registration, molePath: true)
    let fromAbove = above.gasInputWork(x1: [above.bodies[0].kernel.state.positions], h: h, inputs: [WorldGasPieceInput(total: 0.2 * limit)])
    try expect(fromBelow != 0.0 && abs(fromBelow - backward) <= 1e-3 * abs(backward) && fromAbove == 0.0,
               "limit kink: from below \(fromBelow) (backward difference \(backward)), inside the limit branch \(fromAbove)")
    print("GS8 booked=\(booked) central=\(central) rel=\(relative) kinkFromBelow=\(fromBelow) backward=\(backward) limitBranch=\(fromAbove)")
}

private func testGS9GasReadings() throws {
    // Readings at the committed moles: P = P_k(n) of the P3-M map, pressureDelta = P - p_env, occupancy = n/n_std (no
    // liquid), fillRatio n/n_std, limit ratio n/N(1), branch; the standard state reads the 1.x reference-geometry pressure
    // of the oracle (cycle-1x.ndjson at the standard hold, 1.x Region.equilibriumArea with 40 bisections: 1e-9); above N(1)
    // the branch is `limit`, the fill 1 and P = nRT/V(1).
    let f = try gasFixture()
    let oracle = try String(contentsOf: gasOracleDirectory.appendingPathComponent("cycle-1x.ndjson"), encoding: .utf8)
        .split(separator: "\n").map { try JSONDecoder().decode(Oracle1xCycleRecord.self, from: Data($0.utf8)) }
    guard let standard1x = oracle.first(where: { $0.frame == 120 }) else { throw TestFailure.assertion("oracle frame 120") }
    var world = try gasWorld(f, drag: true, molePath: true)
    var result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
    let standard = result.segments.last!.gas!.readings[0]
    let map = world.gas.cell(0)!.map
    let expected = map.state(moles: standard.moles)
    try expect(standard.pressure == expected.pressure && standard.pressureDelta == expected.pressure - P3GasConstants.standardAtmosphere
               && standard.occupancy == standard.moles / f.registration.standardMoles && standard.standardRatio == standard.occupancy
               && standard.limitRatio == standard.moles / f.registration.limitMoles && standard.branch == .normal,
               "standard readings must be the map state at n")
    let pressureRel = abs(standard.pressureDelta - standard1x.referencePressureDeltaPa) / standard1x.referencePressureDeltaPa
    let moleRel = abs(standard.moles - standard1x.moles) / standard1x.moles
    try expect(pressureRel <= 1e-9 && moleRel <= 1e-12, "standard pressure vs the 1.x reference-geometry pressure: \(standard.pressureDelta) vs \(standard1x.referencePressureDeltaPa)")
    world.gasRamp(body: 0, to: .maximum)
    for _ in 0..<60 { result = world.step(dt: frameDt, substeps: 2, gravity: .zero) }
    var settings = world.gas.settings
    settings.overInflationRecoverySlider = 0.0
    world.setGasSettings(settings)
    world.gasInflateOnce(body: 0)
    for _ in 0..<13 { result = world.step(dt: frameDt, substeps: 2, gravity: .zero) }
    let top = result.segments.last!.gas!.readings[0]
    let v1 = map.limitGasVolume
    try expect(top.branch == .limit && top.fill == 1.0 && world.bodies[0].kernel.fill == 1.0 && abs(top.pressure - top.moles * P3GasConstants.rt / v1) <= 1e-12 * top.pressure
               && top.limitRatio > 1.0, "above N(1): branch \(top.branch) fill \(top.fill) P \(top.pressure) limitRatio \(top.limitRatio)")
    print("GS9 standardDeltaP=\(standard.pressureDelta) 1x=\(standard1x.referencePressureDeltaPa) rel=\(pressureRel) snapshot1x=\(standard1x.pressureDeltaPa) limitDeltaP=\(top.pressureDelta) limitRatio=\(top.limitRatio)")
}

private func testGS10GasInputShaping() throws {
    // The prescribed input of a piece (WorldGasPieceInput.make and the commands), against the 1.x rules: automatic inflation
    // to the standard moles, the over-inflation recovery rate slider/100 (n_max - n_std)/0.2 down to n_std, skin and nozzle
    // leaks p rate / RT, the hold rate p V / (RT 0.5 s), the 95% removal cap, forbidden over-inflation (once cut to the room,
    // toMax refused), toEmpty refused while inflating automatically, a deflation limited by the scheduled removals, and the
    // zero-order hold booking a frame's channel in the piece that holds the frame start.
    let f = try gasFixture()
    var world = try gasWorld(f, drag: false)
    let base = world.gas.cell(0)!
    let s = WorldGasSettings()
    let nStd = base.standardMoles, nMax = base.limitMoles, rt = s.rt, p = s.ambientPressure
    let empty = GasRateChannel()
    let h = 1.0 / 240.0
    func input(_ cell: WorldGasCell, _ settings: WorldGasSettings = WorldGasSettings(), channel: GasRateChannel = GasRateChannel(), pending: Double = 0.0, dt: Double = 1.0 / 240.0, hold: (start: Double, end: Double)? = nil, from t0: Double = 0.0) -> WorldGasPieceInput {
        WorldGasPieceInput.make(cell: cell, channel: channel, pendingAfter: pending, settings: settings, from: t0, to: t0 + dt, holdFrame: hold)
    }
    var checks: [String] = []
    var c = base
    c.moles = 0.9 * nStd
    c.autoInflating = true
    let autoSmall = input(c), autoLarge = input(c, dt: 100.0)
    try expect(abs(autoSmall.automatic - p * s.autoInflateRate / rt * h) <= 1e-15 * nStd && autoLarge.automatic == nStd - c.moles, "automatic inflation: \(autoSmall.automatic) \(autoLarge.automatic)")
    c = base
    c.moles = 1.5 * nStd
    let recoverySmall = input(c), recoveryLarge = input(c, dt: 1e4)
    let rate = s.overInflationRecoverySlider / 100.0 * (nMax - nStd) / 0.2
    try expect(abs(recoverySmall.recovery + rate * h) <= 1e-15 * nStd && recoveryLarge.recovery == -(c.moles - nStd) && recoverySmall.vented == 0.0, "recovery: \(recoverySmall.recovery) \(recoveryLarge.recovery)")
    var leaks = WorldGasSettings()
    leaks.skinLeakEnabled = true
    leaks.nozzleLeakEnabled = true
    leaks.overInflationRecoverySlider = 0.0
    let leak = input(base, leaks)
    try expect(abs(leak.skinLeak + p * leaks.skinLeakRate / rt * h) <= 1e-18 && abs(leak.nozzleLeak + p * leaks.nozzleLeakRate / rt * h) <= 1e-18 && leak.vented == -leak.nozzleLeak,
               "leaks: \(leak.skinLeak) \(leak.nozzleLeak) vented \(leak.vented)")
    c = base
    c.hold = 1
    let holdUp = input(c)
    c.hold = -1
    let holdDown = input(c)
    try expect(abs(holdUp.hold - p * s.singleInflateVolume / (rt * 0.5) * h) <= 1e-15 * nStd && abs(holdDown.hold + p * s.singleDeflateVolume / (rt * 0.5) * h) <= 1e-15 * nStd, "hold rates")
    var impulse = GasRateChannel()
    impulse.add(amount: -0.97 * base.moles, from: 0.0, duration: 0.0)
    let capped = input(base, channel: impulse)
    try expect(abs(capped.total + 0.95 * base.moles) <= 1e-15 * base.moles && capped.removalScale < 1.0, "95% cap: \(capped.total / base.moles)")
    var ramp = GasRateChannel()
    ramp.add(amount: 1.0, from: 0.0, duration: 1.0 / 120.0)
    let first = input(base, channel: ramp, hold: (0.0, 1.0 / 120.0)), second = input(base, channel: ramp, hold: (0.0, 1.0 / 120.0), from: h)
    try expect(abs(first.scheduled - 1.0) <= 1e-15 && second.scheduled == 0.0 && abs(input(base, channel: ramp).scheduled - 0.5) <= 1e-15, "zero-order hold books the frame in its first piece")
    checks.append("auto=\(autoSmall.automatic) recovery=\(recoverySmall.recovery) cap=\(capped.total / base.moles)")
    // Commands in a World.
    var forbid = WorldGasSettings()
    forbid.allowOverInflation = false
    world.setGasSettings(forbid)
    world.gasInflateOnce(body: 0)
    world.gasRamp(body: 0, to: .maximum)
    try expect(world.gas.channels[0].isEmpty, "at n_std with over-inflation forbidden: once cut to zero room, toMax refused")
    world.setGasSettings(WorldGasSettings())
    world.gasDeflateOnce(body: 0)
    world.setGasSettings(forbid)
    world.gasInflateOnce(body: 0)
    try expect(abs(world.gas.channels[0].remaining(after: world.inputTime)) <= 1e-15 * nStd, "a puff is cut to the room left by the committed plus scheduled moles")
    world.setGasSettings(WorldGasSettings())
    world.gasAutoInflate(true, body: 0)
    let scheduledBefore = world.gas.channels[0].remaining(after: world.inputTime)
    world.gasRamp(body: 0, to: .empty)
    try expect(world.gas.channels[0].remaining(after: world.inputTime) == scheduledBefore, "toEmpty is refused while inflating automatically")
    world.gasAutoInflate(false, body: 0)
    var huge = WorldGasSettings()
    huge.singleDeflateVolume = 1.0
    world.setGasSettings(huge)
    world.gasDeflateOnce(body: 0)
    world.gasDeflateOnce(body: 0)
    let channel = world.gas.channels[0]
    let removal = channel.pieces.filter { $0.rate < 0 }.reduce(0.0) { $0 - $1.rate * ($1.end - $1.start) } - channel.impulses.filter { $0.amount < 0 }.reduce(0.0) { $0 + $1.amount }
    try expect(abs(removal - world.gas.cell(0)!.moles) <= 1e-12 * nStd, "deflations are limited by the scheduled removals: \(removal) vs \(world.gas.cell(0)!.moles)")
    // Automatic inflation in a World (rate 10x the 1.x default) stops exactly at n_std and switches itself off.
    var fast = WorldGasSettings()
    fast.autoInflateRate *= 10.0
    var auto = try gasWorld(f, drag: false, settings: fast)
    auto.gasDeflateOnce(body: 0)
    for _ in 0..<12 { _ = auto.step(dt: frameDt, substeps: 2, gravity: .zero) }
    auto.gasAutoInflate(true, body: 0)
    for _ in 0..<24 { try expect(auto.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "automatic inflation run") }
    try expect(auto.gas.cell(0)!.moles == nStd && !auto.gas.cell(0)!.autoInflating, "automatic inflation stops at n_std: \(auto.gas.cell(0)!.moles) vs \(nStd)")
    // Holding inflate with over-inflation forbidden (1.x inflateHold, requirement 4.1.4.3; recovery off so nothing else
    // pulls the moles back): the hold refills a deflation and stops at the standard gas goal n_std, never above it.
    var holdSettings = forbid
    holdSettings.overInflationRecoverySlider = 0.0
    var held = try gasWorld(f, drag: false, settings: holdSettings)
    held.gasDeflateOnce(body: 0)
    for _ in 0..<12 { try expect(held.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "deflation before the hold") }
    let holdStart = held.gas.cell(0)!.moles
    held.gasHold(1, body: 0)
    var holdAdded = 0.0, holdPeak = 0.0
    for _ in 0..<90 {
        let result = held.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "forbidden over-inflation hold run: \(result.stopReason)")
        for segment in result.segments {
            let reading = segment.gas!.readings[0]
            holdAdded += reading.input.hold
            holdPeak = max(holdPeak, reading.moles)
        }
    }
    held.gasHold(nil, body: 0)
    try expect(holdStart < 0.99 * nStd && abs(held.gas.cell(0)!.moles - nStd) <= 1e-12 * nStd && holdPeak <= nStd * (1.0 + 1e-14) && abs(holdAdded - (nStd - holdStart)) <= 1e-12 * nStd,
               "a forbidden over-inflation hold stops at n_std: start \(holdStart / nStd) end \(held.gas.cell(0)!.moles / nStd) peak \(holdPeak / nStd) added \(holdAdded)")
    checks.append("holdStop=\(held.gas.cell(0)!.moles / nStd) holdPeak=\(holdPeak / nStd)")
    print("GS10 \(checks.joined(separator: " ")) autoStop=\(auto.gas.cell(0)!.moles)")
    _ = empty
}

private func testGS11GasKnotEvents() throws {
    // Q24 and 1.x PhysicsWorld.inflate on a round from the deflated state (n = N(0) < 1% n_std, open, not armed):
    // toStandard ties it once (autoTie); toEmpty unties it exactly once, in the piece where n first falls below 1% of n_std;
    // tied again by command while empty it stays tied (disarmed); an inflation of a tied body does not tie again; opened and
    // inflated it ties again. Event sequence autoTie, autoUntie, tie, open, autoTie.
    let f = try gasFixture()
    var world = try gasWorld(f, frame: .deflated, drag: true, tied: false)
    let nStd = f.registration.standardMoles
    try expect(!world.gas.cell(0)!.untieArmed && world.gas.cell(0)!.moles < 0.01 * nStd, "deflated start: empty and not armed")
    var untiePieces: [(before: Double, after: Double)] = []
    // Known slow-tail fixture (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 1.4 and 5.2): one piece of
    // the event run converges linearly (q about 0.955) and uses up the Newton outer cap C even at 64. The event run may
    // split only on `outerBudgetExhausted`; after the split every committed piece and island solve is converged, and the
    // event sequence below is unchanged. The splits are printed (frame, piece start, depth, outers).
    var exhaustedSplits: [String] = []
    var runFrame = 0
    func run(_ frames: Int) throws {
        for _ in 0..<frames {
            var n = world.gas.cell(0)!.moles
            let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
            try expect(result.stopReason == .converged && result.failedPieces.count == result.splits
                       && result.failedPieces.allSatisfy({ $0.reason == .outerBudgetExhausted }),
                       "event run frame \(runFrame): \(result.stopReason), splits \(result.splitCauses) must only be outerBudgetExhausted")
            try expect(result.segments.allSatisfy { $0.stopReason == .converged && $0.islandSolves.allSatisfy { $0.superseded || $0.stopReason == .converged } },
                       "event run frame \(runFrame): every committed piece must be converged after the split")
            for piece in result.failedPieces {
                exhaustedSplits.append("frame \(runFrame) t=\(piece.time) depth=\(piece.splitDepth) outers=\(piece.outerIterations)")
            }
            runFrame += 1
            for segment in result.segments {
                let reading = segment.gas!.readings[0]
                if segment.gas!.events.contains(where: { $0.kind == .autoUntie }) { untiePieces.append((n, reading.moles)) }
                n = reading.moles
            }
        }
    }
    world.gasRamp(body: 0, to: .standard)
    try run(66)
    try expect(world.gas.cell(0)!.tied && world.gas.cell(0)!.untieArmed, "standard: tied and armed")
    world.gasRamp(body: 0, to: .empty)
    try run(66)
    try expect(!world.gas.cell(0)!.tied, "empty: untied")
    world.setNozzleTied(true, body: 0)
    try run(6)
    try expect(world.gas.cell(0)!.tied, "tied while empty stays tied")
    world.gasInflateOnce(body: 0)
    world.setNozzleTied(false, body: 0)
    world.gasInflateOnce(body: 0)
    try run(2)
    let kinds = world.gas.events.map(\.kind)
    try expect(kinds == [.autoTie, .autoUntie, .tie, .open, .autoTie], "event sequence: \(kinds)")
    try expect(untiePieces.count == 1 && untiePieces[0].before >= 0.01 * nStd && untiePieces[0].after < 0.01 * nStd,
               "the untie fires once, where n crosses 1%: \(untiePieces)")
    // 1.x PhysicsWorld.inflate ties before it refuses: toMax with over-inflation forbidden on an open nozzle ties it (and
    // schedules nothing); an inflate hold on an open nozzle ties it once when it begins and not again while it is held.
    var forbid = WorldGasSettings()
    forbid.allowOverInflation = false
    var open = try gasWorld(f, drag: false, tied: false, settings: forbid)
    open.gasRamp(body: 0, to: .maximum)
    try expect(open.gas.cell(0)!.tied && open.gas.events.map(\.kind) == [.autoTie] && open.gas.channels[0].isEmpty,
               "toMax refused by forbidden over-inflation still ties first: tied \(open.gas.cell(0)!.tied) events \(open.gas.events.map(\.kind))")
    open.setNozzleTied(false, body: 0)
    open.gasHold(1, body: 0)
    for _ in 0..<3 { try expect(open.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "hold run") }
    open.gasHold(nil, body: 0)
    let openKinds = open.gas.events.map(\.kind)
    try expect(open.gas.cell(0)!.tied && openKinds == [.autoTie, .open, .autoTie], "an inflate hold ties an open nozzle once: \(openKinds)")
    print("GS11 exhaustedSplits=\(exhaustedSplits) events=\(kinds.map(\.rawValue)) untieAt=\(untiePieces[0].after / nStd) before=\(untiePieces[0].before / nStd) forbiddenToMaxAndHold=\(openKinds.map(\.rawValue))")
}

private func testGS12GasVariableMass() throws {
    // Design D.2 and Q58 item 20 at a piece start (World.applyGasMassUpdate on a copy, then compared with what the World
    // applied): masses scale by r = M(n0)/M; growing, momentum is conserved (1e-14), velocities are v/r and the loss is
    // KE (1 - 1/r) >= 0; shrinking, velocities stay bitwise and the outflow row is -KE (1 - r); the weight ratio is W/M of
    // the 1.x formula at n0; the World's next piece books the same numbers bitwise.
    let f = try gasFixture()
    let v = gasSwirl(f.asset.materialPositions(for: .normal))
    var world = try gasWorld(f, velocities: v, drag: true, molePath: true)
    world.gasRamp(body: 0, to: .maximum)
    _ = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    func check(_ label: String, grow: Bool) throws -> String {
        var probe = world
        let cell = world.gas.cell(0)!
        let target = cell.masses(moles: cell.moles, ambientDensity: WorldGasConstants.standardAirDensity)
        let r = target.inertial / cell.inertialMass
        let p0 = momentumNow(probe), k0 = kineticNow(probe)
        let v0 = probe.bodies[0].kernel.state.velocities
        let w0 = probe.bodies[0].kernel.state.inverseMasses
        let update = probe.applyGasMassUpdate()
        let p1 = momentumNow(probe)
        let v1 = probe.bodies[0].kernel.state.velocities, w1 = probe.bodies[0].kernel.state.inverseMasses
        try expect((r > 1.0) == grow, "\(label): mass ratio \(r)")
        try expect(zip(w0, w1).allSatisfy { $0.1 == $0.0 / r }, "\(label): masses scale by r")
        if grow {
            try expect((p1 - p0).length <= 1e-14 * p0.length && zip(v0, v1).allSatisfy { $0.1 == $0.0 / r }, "\(label): momentum \(p0) -> \(p1)")
            try expect(update.loss >= 0.0 && abs(update.loss - k0 * (1.0 - 1.0 / r)) <= 1e-12 * update.loss && update.outflow == 0.0, "\(label): loss \(update.loss)")
        } else {
            try expect(zip(v0, v1).allSatisfy { $0.0 == $0.1 }, "\(label): velocities stay")
            try expect(update.outflow <= 0.0 && abs(update.outflow + k0 * (1.0 - r)) <= 1e-12 * abs(update.outflow) && update.loss == 0.0, "\(label): outflow \(update.outflow)")
        }
        let ratio = probe.weightRatio(body: 0)
        try expect(abs(ratio - target.weight / target.inertial) <= 1e-15 * abs(ratio), "\(label): weight ratio")
        let result = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        let record = result.segments[0].gas!
        try expect(record.massAccretionLoss == update.loss && record.massOutflowKinetic == update.outflow, "\(label): the World books the same update")
        return "\(label): r=\(r) loss=\(update.loss) outflow=\(update.outflow) momentum=\(p0.length)->\(p1.length) ratio=\(ratio)"
    }
    let grow = try check("grow", grow: true)
    world.gasRamp(body: 0, to: .standard)
    _ = world.step(dt: frameDt, substeps: 1, gravity: .zero)
    let shrink = try check("shrink", grow: false)
    print("GS12 \(grow) | \(shrink)")
}

private func testGS13GasLedger() throws {
    // Energy ledger with the gas rows (zero gravity, drag and tau on, swirl): Delta KE + Delta Pi + drag + material +
    // massAccretionLoss - gasInputWork - massOutflowKinetic over 12 frames of a toMax ramp (growing) and a toStandard ramp from
    // the max frame (shrinking); the residual (implicit Euler numerical dissipation) falls with the substeps and stays
    // below 5% of the booked rows at 16 substeps, and without the mass rows the balance is off by more than twice that.
    let f = try gasFixture()
    func run(_ frame: AssetFrame, target: WorldGasTarget, substeps: Int) throws -> (residual: Double, mass: Double, scale: Double, input: Double) {
        let v = gasSwirl(f.asset.materialPositions(for: frame))
        var world = try gasWorld(f, frame: frame, velocities: v, drag: true, molePath: true)
        _ = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        let k0 = kineticNow(world)
        let e0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        world.gasRamp(body: 0, to: target)
        var dissipation = 0.0, input = 0.0, mass = 0.0, scale = 0.0
        for _ in 0..<12 {
            let result = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
            try expect(result.stopReason.isSuccess && result.splits == 0, "ledger run: \(result.stopReason)")
            for segment in result.segments {
                let gas = segment.gas!
                dissipation += segment.dragDissipation + segment.materialDissipation
                input += segment.gasInputWork
                mass += gas.massAccretionLoss - gas.massOutflowKinetic
                scale += abs(segment.gasInputWork) + gas.massAccretionLoss + abs(gas.massOutflowKinetic) + segment.dragDissipation + abs(segment.materialDissipation)
            }
        }
        let balance = kineticNow(world) - k0 + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - e0 + dissipation
        return (balance + mass - input, mass, scale, input)
    }
    var lines: [String] = []
    for (frame, target) in [(AssetFrame.normal, WorldGasTarget.maximum), (.max, .standard)] {
        let coarse = try run(frame, target: target, substeps: 8), fine = try run(frame, target: target, substeps: 16)
        try expect(abs(fine.residual) < abs(coarse.residual) && abs(fine.residual) <= 0.05 * fine.scale, "\(frame)->\(target): residual \(coarse.residual) -> \(fine.residual) scale \(fine.scale)")
        try expect(abs(fine.residual - fine.mass) > 2.0 * 0.05 * fine.scale || abs(fine.mass) > 2.0 * abs(fine.residual), "\(frame)->\(target): the mass rows must matter: \(fine.mass)")
        lines.append("\(frame)->\(target): residual8=\(coarse.residual) residual16=\(fine.residual) ratio=\(coarse.residual / fine.residual) massRows=\(fine.mass) input=\(fine.input) scale=\(fine.scale)")
    }
    print("GS13 " + lines.joined(separator: " | "))
}

private func testGS14GasLiquidOccupancy() throws {
    // Design D.2 liquid occupancy (C13) with a fixed liquid volume V_L = V_std/4 (liquid inputs are P3-E): registered at the
    // normal frame the body holds n = N(0.5; V_L) = (1 - V_L/V_std) n_std, reads occupancy n/n_std + V_L/V_std = 1 and keeps
    // the fill 0.5 (the dry map would put the same moles at a smaller form); toStandard at occupancy 1 adds nothing; two
    // deflations and toStandard return to the same gas goal; with over-inflation forbidden a puff is cut to zero and the
    // automatic inflation stops at the gas goal; toMax ends at (1 - V_L/V(1)) n_max, the limit form f = 1; the masses carry
    // rho_w V_L (1.x Region.liquidMass) in inertia and weight; Q24 does not untie while the liquid stays.
    let f = try gasFixture()
    let registration = f.registration
    let liquid = 0.25 * registration.standardVolume
    var forbid = WorldGasSettings()
    forbid.allowOverInflation = false
    var world = try gasWorld(f, drag: true, register: false, settings: forbid)
    world.registerGas(body: 0, registration: registration, liquidVolume: liquid)
    let nStd = registration.standardMoles
    let goal = world.gas.cell(0)!.standardGasGoal
    let n0 = world.gas.cell(0)!.moles
    let dry = P3FillMap(response: registration.response, softness: 50.0, ambientPressure: P3GasConstants.standardAtmosphere, liquidVolume: 0.0)
    try expect(abs(n0 / nStd - 0.75) <= 1e-12 && abs(goal - n0) <= 1e-12 * nStd && abs(world.gas.cell(0)!.occupancy(moles: n0) - 1.0) <= 1e-12,
               "registered wet: n/n_std \(n0 / nStd) goal \(goal / nStd) occupancy \(world.gas.cell(0)!.occupancy(moles: n0))")
    try expect(abs(world.gas.cell(0)!.fill(moles: n0) - 0.5) <= 1e-12 && dry.fill(forMoles: n0) < 0.45,
               "the liquid is counted: fill \(world.gas.cell(0)!.fill(moles: n0)) vs dry \(dry.fill(forMoles: n0))")
    world.gasRamp(body: 0, to: .standard)
    world.gasInflateOnce(body: 0)
    let scheduledAtFull = world.gas.channels[0].remaining(after: world.inputTime)
    try expect(abs(scheduledAtFull) <= 1e-12 * nStd, "at occupancy 1: toStandard schedules nothing and a forbidden puff is cut to zero: \(scheduledAtFull)")
    world.gasDeflateOnce(body: 0)
    world.gasDeflateOnce(body: 0)
    world.gasRamp(body: 0, to: .standard)
    var reading: WorldGasReading?
    for _ in 0..<61 {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "wet toStandard run: \(result.stopReason)")
        reading = result.segments.last!.gas!.readings[0]
    }
    try expect(abs(world.gas.cell(0)!.moles - goal) <= 1e-12 * nStd && abs(reading!.occupancy - 1.0) <= 1e-12 && abs(reading!.fill - 0.5) <= 1e-12,
               "wet toStandard returns to the gas goal: n \(world.gas.cell(0)!.moles / nStd) occupancy \(reading!.occupancy) fill \(reading!.fill)")
    let cell = world.gas.cell(0)!
    let expected = registration.masses(moles: cell.moles, fill: cell.fill(moles: cell.moles), molarMass: WorldGasConstants.molarMassAir,
                                       ambientDensity: WorldGasConstants.standardAirDensity, liquidVolume: liquid)
    let dryMasses = registration.masses(moles: cell.moles, fill: cell.fill(moles: cell.moles), molarMass: WorldGasConstants.molarMassAir,
                                        ambientDensity: WorldGasConstants.standardAirDensity)
    try expect(abs(cell.inertialMass - expected.inertial) <= 1e-14 * expected.inertial && abs(expected.inertial - dryMasses.inertial - WorldGasConstants.waterDensity * liquid) <= 1e-14 * expected.inertial
               && abs(world.weightRatio(body: 0) - expected.weight / expected.inertial) <= 1e-14 && abs(HandAnchor.inertialMass(world.bodies[0].kernel) - expected.inertial) <= 1e-12 * expected.inertial,
               "wet masses: \(cell.inertialMass) vs \(expected.inertial), weight ratio \(world.weightRatio(body: 0))")
    // Automatic inflation from below stops at the gas goal.
    world.gasDeflateOnce(body: 0)
    for _ in 0..<13 { _ = world.step(dt: frameDt, substeps: 2, gravity: .zero) }
    world.gasAutoInflate(true, body: 0)
    for _ in 0..<200 { try expect(world.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "wet automatic inflation run") }
    try expect(abs(world.gas.cell(0)!.moles - world.gas.cell(0)!.standardGasGoal) <= 1e-15 * nStd && !world.gas.cell(0)!.autoInflating,
               "wet automatic inflation stops at the gas goal: \(world.gas.cell(0)!.moles / nStd)")
    // An inflate hold with over-inflation forbidden stops at the same gas goal (the liquid takes its share of the capacity).
    world.gasDeflateOnce(body: 0)
    for _ in 0..<13 { _ = world.step(dt: frameDt, substeps: 2, gravity: .zero) }
    world.gasHold(1, body: 0)
    var wetHoldPeak = 0.0
    for _ in 0..<90 {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "wet hold run: \(result.stopReason)")
        wetHoldPeak = max(wetHoldPeak, result.segments.map { $0.gas!.readings[0].moles }.max()!)
    }
    world.gasHold(nil, body: 0)
    try expect(abs(world.gas.cell(0)!.moles - goal) <= 1e-12 * nStd && wetHoldPeak <= goal + 1e-14 * nStd,
               "wet forbidden hold stops at the gas goal: n \(world.gas.cell(0)!.moles / nStd) peak \(wetHoldPeak / nStd) goal \(goal / nStd)")
    // toMax (over-inflation allowed) ends at the limit gas goal, the limit form.
    world.setGasSettings(WorldGasSettings())
    var settings = world.gas.settings
    settings.overInflationRecoverySlider = 0.0
    world.setGasSettings(settings)
    world.gasRamp(body: 0, to: .maximum)
    for _ in 0..<61 {
        let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(result.stopReason.isSuccess, "wet toMax run: \(result.stopReason)")
        reading = result.segments.last!.gas!.readings[0]
    }
    let limitGoal = (1.0 - liquid / registration.limitVolume) * registration.limitMoles
    try expect(abs(world.gas.cell(0)!.moles - limitGoal) <= 1e-12 * nStd && reading!.fill >= 1.0 - 1e-9 && reading!.occupancy > 1.0,
               "wet toMax: n \(world.gas.cell(0)!.moles) vs \(limitGoal), fill \(reading!.fill)")
    // toEmpty drains the gas only: the liquid keeps the body from counting as empty (no untie).
    world.gasRamp(body: 0, to: .empty)
    for _ in 0..<70 { try expect(world.step(dt: frameDt, substeps: 2, gravity: .zero).stopReason.isSuccess, "wet toEmpty run") }
    try expect(world.gas.cell(0)!.moles < 0.01 * nStd && world.gas.cell(0)!.tied && !world.gas.events.contains { $0.kind == .autoUntie },
               "the liquid keeps the knot: n \(world.gas.cell(0)!.moles / nStd) tied \(world.gas.cell(0)!.tied)")
    print("GS14 liquid/Vstd=0.25 n0/nStd=\(n0 / nStd) fill=\(world.gas.cell(0)!.fill(moles: n0)) dryFill=\(dry.fill(forMoles: n0)) massWet=\(expected.inertial) massDry=\(dryMasses.inertial) limitGoal/nMax=\(limitGoal / registration.limitMoles) emptyN/nStd=\(world.gas.cell(0)!.moles / nStd)")
}

/// The coast protocol of the P3-D1 dynamics (round normal at rest, 1/240 s pieces, toMax at piece 24 and toStandard at
/// piece 192, 360 pieces, no air drag and no hand): `observe` sees the World before and after every piece and the result.
private func gasCoastRun(_ f: GasFixture, molePath: Bool, gravity: Vec2, observe: (World, World, WorldStepResult) throws -> Void) throws {
    var world = try gasWorld(f, drag: false, molePath: molePath)
    for k in 0..<360 {
        if k == 24 { world.gasRamp(body: 0, to: .maximum) }
        if k == 192 { world.gasRamp(body: 0, to: .standard) }
        let before = world
        let result = world.step(dt: hSegment, substeps: 1, gravity: gravity)
        try expect(result.stopReason.isSuccess && result.splits == 0 && result.segments.count == 1, "coast piece \(k): \(result.stopReason) splits \(result.splits)")
        try observe(before, world, result)
    }
}

private func testGS15GasGravityFactor() throws {
    // Design D.2 gravity factor W(n)/M(n) (the W34 pattern on a mole-path body): with gravity, no air drag and no hand the
    // internal forces sum to zero, so over every piece of the coast protocol (toMax, over-inflation recovery, toStandard)
    // the momentum after the piece minus the momentum after the piece-start mass update is h g W(n0), W the 1.x weight mass
    // M_latex + n M_air - rho V(Phi(n0)) computed independently; i.e. the centroid accelerates with g W(n0)/M(n0). The
    // body's constant phase-2 ratio differs from W/M by far more than the tolerance while the moles change.
    let f = try gasFixture()
    var worst = 0.0, constantGap = 0.0
    var ratioRange = (Double.infinity, -Double.infinity)
    var pieces = 0
    try gasCoastRun(f, molePath: true, gravity: gasGravity) { before, after, _ in
        let cell = before.gas.cell(0)!
        var probe = before
        _ = probe.applyGasMassUpdate()
        let masses = f.registration.masses(moles: cell.moles, fill: cell.fill(moles: cell.moles), molarMass: WorldGasConstants.molarMassAir,
                                           ambientDensity: WorldGasConstants.standardAirDensity)
        let impulse = momentumNow(after) - momentumNow(probe)
        worst = max(worst, (impulse - gasGravity * (hSegment * masses.weight)).length / (hSegment * gasGravity.length * masses.inertial))
        let ratio = masses.weight / masses.inertial
        constantGap = max(constantGap, abs(ratio - f.ratio))
        ratioRange = (min(ratioRange.0, ratio), max(ratioRange.1, ratio))
        pieces += 1
    }
    try expect(pieces == 360 && worst <= 1e-9, "centroid acceleration must be g W(n0)/M(n0) on every piece: worst relative \(worst) over \(pieces) pieces")
    try expect(constantGap >= 1e3 * 1e-9, "the fixture must separate W(n)/M(n) from the constant ratio: \(constantGap)")
    print("GS15 pieces=\(pieces) worstAccelerationRel=\(worst) weightRatioRange=\(ratioRange.0)...\(ratioRange.1) constantRatio=\(f.ratio) maxGapToConstant=\(constantGap)")
}

private func testGS16GasFailedAndSplitPiece() throws {
    // Design D.3 and decision 273 atomicity with gas (W42 wall fixture: the fan disc of W13, registered as a mole-path gas
    // body whose M(n_std) is 1.2x its Kernel mass, moving parallel to the wall, toMax commanded, over-inflation recovery
    // off): (i) without splits the piece fails and the World is bitwise unchanged (positions, velocities, masses, fill, time,
    // moles, masses and weight ratio of the cell, channel, events), and the frozen record carries the piece-end moles
    // n0 + (n_max - n_std) h / T; (ii) with splits the same frame commits two halves, each books its own mass update (the
    // first the 1.2x accretion from rest mass, the second the growth over the first half, both > 0; the first equals the
    // update on a copy of the start World bitwise) and the halves' inputs add up to the frame's.
    let radius = 0.005
    let gap = 0.5 * hContact
    var settings = WorldGasSettings()
    settings.overInflationRecoverySlider = 0.0
    let registration = try fanGasRegistration(radius: radius, count: 16, mass: 1.2e-4)
    func fixture(maxSplitDepth: Int) throws -> World {
        var body = try fanKernel(boundary: circle(center: .zero, radius: radius, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
        body.state.velocities = body.state.velocities.map { _ in Vec2(x: 0.0, y: 0.05) }
        let wall = movingRectangle(x0: -radius - gap - 0.01, x1: -radius - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0), stop: hSegment)
        var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, obstacles: [wall], maxSplitDepth: maxSplitDepth))
        world.setGasSettings(settings)
        world.registerGas(body: 0, registration: registration, molePath: true)
        world.gasRamp(body: 0, to: .maximum)
        return world
    }
    func cellBits(_ world: World) -> [UInt64] {
        let c = world.gas.cell(0)!
        return [c.moles, c.inertialMass, c.weightRatio, c.totalInput, c.totalOutput, world.gas.channels[0].remaining(after: 0.0), world.inputTime].map(\.bitPattern)
            + [c.onMolePath ? 1 : 0, c.tied ? 1 : 0, UInt64(world.gas.events.count)]
    }
    let nStd = registration.standardMoles
    let delta = (registration.limitMoles - nStd) * hSegment / settings.effectiveTransitionDuration
    var failing = try fixture(maxSplitDepth: 0)
    let n0 = failing.gas.cell(0)!.moles
    let before = (stateSnapshot(failing), massBits(failing), cellBits(failing))
    let failed = failing.step(dt: hSegment, substeps: 1, gravity: .zero)
    guard let record = failed.failure else { throw TestFailure.assertion("fixture: the unsplit gas piece must fail: \(failed.stopReason)") }
    try expect(failed.segments.isEmpty && stateSnapshot(failing) == before.0 && massBits(failing) == before.1 && cellBits(failing) == before.2,
               "a failed gas piece must leave the World bitwise unchanged (\(failed.stopReason))")
    let frozenMoles = record.inputMoles.first.flatMap { $0 } ?? .nan
    try expect(abs(frozenMoles - (n0 + delta)) <= 1e-15 * nStd, "the frozen record carries the piece-end moles: \(frozenMoles) vs \(n0 + delta) (n0 \(n0))")
    var split = try fixture(maxSplitDepth: 3)
    var probe = split
    let firstUpdate = probe.applyGasMassUpdate()
    let halves = split.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(halves.stopReason.isSuccess && halves.splits == 1 && halves.segments.count == 2, "fixture: one successful split: \(halves.stopReason) splits \(halves.splits)")
    let records = halves.segments.map { $0.gas! }
    let inputs = records.map { $0.readings[0].input.total }
    try expect(records[0].massAccretionLoss == firstUpdate.loss && firstUpdate.loss > 0.0 && records[1].massAccretionLoss > 0.0 && records.allSatisfy { $0.massOutflowKinetic == 0.0 },
               "every half books its own mass update: \(records.map(\.massAccretionLoss)) (start copy \(firstUpdate.loss))")
    try expect(abs(inputs.reduce(0.0, +) - delta) <= 1e-15 * nStd && abs(split.gas.cell(0)!.moles - (n0 + delta)) <= 1e-15 * nStd,
               "the halves add the frame's input: \(inputs) vs \(delta)")
    print("GS16 failed: reason=\(failed.stopReason) bitwiseUnchanged=true frozenMoles-n0=\(frozenMoles - n0) delta=\(delta) | split: h=\(halves.segments.map(\.h)) accretionLoss=\(records.map(\.massAccretionLoss)) inputs=\(inputs)")
}

private func testGS17GasRecoveryOverlap1x() throws {
    // 1.x overlap of the over-inflation recovery with toStandard (oracle/recovery-1x.ndjson, the 1.x round born standard and
    // tied, toMax at 0.1 s, toStandard at 0.8 s): 1.x record k is its state after frame k (two 1/240 s substeps), the 2.x
    // coast piece 2k+1. The moles follow 1.x to 2e-3 n_std (the 2.x n_max = N(1) is 0.034% below the 1.x limit), and both
    // stop 2-5% below n_std: toStandard schedules its ramp from the moles at the command while the recovery keeps draining.
    let f = try gasFixture()
    let lines = try String(contentsOf: gasOracleDirectory.appendingPathComponent("recovery-1x.ndjson"), encoding: .utf8).split(separator: "\n")
    let oracle = try lines.map { line -> (frame: Int, moles: Double, tied: Bool) in
        let json = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
        return ((json["frame"] as! NSNumber).intValue, (json["moles"] as! NSNumber).doubleValue, json["tied"] as! Bool)
    }
    var moles: [Double] = [], tied: [Bool] = []
    try gasCoastRun(f, molePath: false, gravity: .zero) { _, _, result in
        moles.append(result.segments[0].gas!.readings[0].moles)
        tied.append(result.segments[0].gas!.readings[0].tied)
    }
    let nStd = f.registration.standardMoles
    let pairs: [(moles1x: Double, tied1x: Bool, moles2x: Double, tied2x: Bool)] = oracle.filter { 2 * $0.frame + 1 < moles.count }.map {
        ($0.moles, $0.tied, moles[2 * $0.frame + 1], tied[2 * $0.frame + 1])
    }
    let worst: Double = pairs.map { abs($0.moles1x - $0.moles2x) }.max()! / nStd
    let end1x: Double = pairs.last!.moles1x, end2x: Double = pairs.last!.moles2x
    try expect(pairs.count == 180 && worst <= 2e-3 && pairs.allSatisfy { $0.tied1x == $0.tied2x }, "moles vs 1.x recovery overlap: worst \(worst) n_std over \(pairs.count) frames")
    try expect(abs(end2x - end1x) <= 2e-3 * nStd && 1.0 - end2x / nStd >= 0.02 && 1.0 - end2x / nStd <= 0.05 && 1.0 - end1x / nStd >= 0.02,
               "both stop below n_std: 2.x \(end2x / nStd) 1.x \(end1x / nStd)")
    print("GS17 frames=\(pairs.count) worstMoles/nStd=\(worst) end2x/nStd=\(end2x / nStd) end1x/nStd=\(end1x / nStd)")
}

// MARK: Integration of P3-A, P3-C1 and P3-D1: combination gates W62-W67

/// Friction frames of the committed state, counted by kind.
private func frameKinds(_ world: World) -> [WorldFrictionFrame.Kind: Int] {
    var kinds: [WorldFrictionFrame.Kind: Int] = [:]
    for frame in world.frictionFrames(x0: world.bodies.map(\.kernel.state.positions), external: world.committedExternal) { kinds[frame.kind, default: 0] += 1 }
    return kinds
}

private func testW62FrictionOnlyOnAdmittedPairs() throws {
    // Design A.3 with C-a: friction frames exist only for admitted pairs, taken after the piece-start transitions.
    // (a) Two discs of different layers overlapping by 200 mm^2, A moving through B at 0.3 m/s, zero gravity, default
    // friction: the committed state builds no cross frame and every piece is bitwise the frictionless World (the same discs
    // in one layer 0.5 h apart do build cross frames). (b) A removing disc resting 0.5 h above the ground (gravity): the
    // piece that excludes its ground pair builds no frame, nor do the following ones. (c) A removing disc resting on a
    // window keeps the window (1.x) and its window frames. (d) A back-layer disc passes at 0.3 m/s through a window of the
    // normal layer (the window part of C8 with default friction): the excluded body-window pair builds no window frame
    // at any piece start and every piece is bitwise the disc alone.
    let a = try layerDisc(center: .zero, velocity: Vec2(x: 0.3, y: 0.0))
    let offset = overlapOffset(200e-6, a: a, b: a, range: 0.04)
    let b = translated(try layerDisc(center: .zero), by: Vec2(x: offset, y: 0.0))
    var excluded = try World(bodies: [a, b], configuration: withFriction(), layers: [.back, .normal])
    var frictionless = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
    let excludedKinds = frameKinds(excluded)
    try expect(excludedKinds[.cross, default: 0] == 0, "(a) an excluded overlapping pair must build no cross frame: \(excludedKinds)")
    let touching = try World(bodies: [try layerDisc(center: .zero), translated(try layerDisc(center: .zero), by: Vec2(x: 0.04 + 0.5 * hContact, y: 0.0))], configuration: withFriction())
    let touchingCross = frameKinds(touching)[.cross, default: 0]
    try expect(touchingCross > 0, "(a) the same discs admitted 0.5 h apart must build cross frames: \(touchingCross)")
    for piece in 0..<24 {
        // The frames the piece would build at its start (checked before the step, which also asserts it per island).
        let startCross = frameKinds(excluded)[.cross, default: 0]
        try expect(startCross == 0, "(a) piece \(piece): an excluded pair must build no cross frame at the piece start: \(startCross)")
        let r = excluded.step(dt: hSegment, substeps: 1, gravity: .zero)
        let q = frictionless.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && q.stopReason.isSuccess && r.segments.allSatisfy { $0.frictionFrames == 0 },
                   "(a) piece \(piece): \(r.stopReason), frames \(r.segments.map(\.frictionFrames))")
        try expect(sameState(excluded, 0, frictionless, 0) && sameState(excluded, 1, frictionless, 1), "(a) piece \(piece): an excluded pair must move bitwise as with mu = 0")
    }
    let overlapAfter = overlapArea(excluded, 0, 1)
    let g = Vec2(x: 0.0, y: -9.80665)
    let resting = try layerDisc(center: Vec2(x: 0.0, y: 0.02 + 0.5 * hContact))
    var groundConfiguration = withFriction()
    groundConfiguration.ground = Ground(y: 0.0)
    var removing = try World(bodies: [resting], configuration: groundConfiguration)
    let groundBefore = frameKinds(removing)[.ground, default: 0]
    try expect(groundBefore > 0, "(b) a disc 0.5 h above the ground must build ground frames: \(groundBefore)")
    removing.setRemoving(true, body: 0)
    var groundFramesAfter = 0
    for piece in 0..<6 {
        let r = removing.step(dt: hSegment, substeps: 1, gravity: g)
        try expect(r.stopReason.isSuccess, "(b) piece \(piece): \(r.stopReason)")
        if piece == 0 {
            try expect(r.segments[0].pairTransitions.contains { $0.pair == .ground(body: 0) && $0.from == .admitted && $0.to == .excluded },
                       "(b) the first piece must exclude the ground pair: \(r.segments[0].pairTransitions)")
        }
        groundFramesAfter += r.segments.reduce(0) { $0 + $1.frictionFrames }
        try expect(groundFramesAfter == 0, "(b) piece \(piece): the pieces of a removing body must build no ground frame: \(groundFramesAfter)")
    }
    try expect(groundFramesAfter == 0, "(b) the pieces of a removing body must build no ground frame: \(groundFramesAfter)")
    let window = KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: -0.1, right: 0.1, bottom: -0.02, top: 0.0))])
    var windowConfiguration = withFriction()
    windowConfiguration.windows = [window]
    var onWindow = try World(bodies: [resting], configuration: windowConfiguration)
    onWindow.setRemoving(true, body: 0)
    var windowFrames = 0
    for piece in 0..<12 {
        let r = onWindow.step(dt: hSegment, substeps: 1, gravity: g)
        try expect(r.stopReason.isSuccess && onWindow.pairState(body: 0, external: 0) == .admitted, "(c) piece \(piece): \(r.stopReason)")
        windowFrames += r.segments.reduce(0) { $0 + $1.frictionFrames }
    }
    let windowKinds = frameKinds(onWindow)
    try expect(windowFrames > 0 && windowKinds[.external, default: 0] > 0 && windowKinds.keys.allSatisfy { $0 == .external },
               "(c) a removing body keeps its window frames: pieces \(windowFrames), end \(windowKinds)")
    let layerWindow = KinematicWindow(radius: 0.0, keyframes: [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: -0.03, right: 0.03, bottom: -0.03, top: 0.03))])
    var layerWindowConfiguration = withFriction()
    layerWindowConfiguration.windows = [layerWindow]
    let crossing = try layerDisc(center: Vec2(x: -0.04, y: 0.0), velocity: Vec2(x: 0.3, y: 0.0))
    var throughWindow = try World(bodies: [crossing], configuration: layerWindowConfiguration, layers: [.back])
    var alone = try World(bodies: [crossing], configuration: withFriction())
    var insidePieces = 0
    for piece in 0..<24 {
        let startExternal = frameKinds(throughWindow)[.external, default: 0]
        try expect(startExternal == 0 && throughWindow.pairState(body: 0, external: 0) == .excluded,
                   "(d) piece \(piece): an excluded body-window pair must build no window frame at the piece start: \(startExternal)")
        let r = throughWindow.step(dt: hSegment, substeps: 1, gravity: .zero)
        let q = alone.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && q.stopReason.isSuccess && r.segments.allSatisfy { $0.frictionFrames == 0 },
                   "(d) piece \(piece): \(r.stopReason), frames \(r.segments.map(\.frictionFrames))")
        try expect(sameState(throughWindow, 0, alone, 0), "(d) piece \(piece): the disc must move bitwise as without the window")
        if throughWindow.bodies[0].kernel.state.positions.contains(where: { abs($0.x) < 0.03 && abs($0.y) < 0.03 }) { insidePieces += 1 }
    }
    try expect(insidePieces == 24, "(d) the disc must overlap the window on every piece: \(insidePieces)")
    print("W62 excluded: crossFrames=0 bitwise24=true overlapAfter=\(overlapAfter)m2 touchingCross=\(touchingCross) | removing: groundFramesBefore=\(groundBefore) groundFramesAfter=\(groundFramesAfter) | window: frames=\(windowFrames) endExternal=\(windowKinds[.external, default: 0]) | layerWindow: windowFrames=0 bitwise24=true insidePieces=\(insidePieces)")
}

private func testW63SeparationAndFrictionOnOnePair() throws {
    // C-a with A on one body pair: a deferred pair carries E_sep and no friction, an admitted pair the barrier (with
    // friction within h) and no E_sep. Two discs overlap by 200 mm^2 at rest, zero gravity, default friction, A (back)
    // returns to the normal layer: every piece before the admission builds no frame, stores E_sep(x1) > 0 and is bitwise
    // the frictionless World; the admission happens at the same piece in both, books separationRelease = 0 (disjoint domains)
    // and builds frames exactly when E_AB(x0) > 0; afterwards no piece stores E_sep. (b) The C9 sequence of W67 (two
    // discs meeting at 0.2 m/s each, A to front, normal, back, normal) in pieces of 1/960 s: every piece in which the pair is
    // deferred builds no friction frame, while its vertices sweep through B's boundary (and so through the band h).
    let a = try layerDisc(center: .zero)
    let offset = overlapOffset(200e-6, a: a, b: a, range: 0.04)
    let b = translated(a, by: Vec2(x: offset, y: 0.0))
    var friction = try World(bodies: [a, b], configuration: withFriction(), layers: [.back, .normal])
    var reference = try World(bodies: [a, b], configuration: WorldConfiguration(boundaryDrag: .decision270), layers: [.back, .normal])
    friction.setLayer(.normal, body: 0)
    reference.setLayer(.normal, body: 0)
    var admittedAt: Int?
    var deferredPieces = 0
    var maxSeparation = 0.0
    var admissionFrames = 0
    var admissionEnergy = 0.0
    var framePiecesAfter = 0
    for piece in 0..<600 {
        let x0 = friction.bodies.map(\.kernel.state.positions)
        let e0 = friction.bodyPairEnergy(0, 1, positions: x0)
        let r = friction.step(dt: hSegment, substeps: 1, gravity: .zero)
        let q = reference.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && q.stopReason.isSuccess && r.segments.count == 1, "piece \(piece): \(r.stopReason) / \(q.stopReason)")
        let segment = r.segments[0]
        if admittedAt == nil {
            if segment.pairTransitions.contains(where: { $0.to == .admitted }) {
                try expect(q.segments[0].pairTransitions == segment.pairTransitions, "piece \(piece): the admission must come at the same piece as without friction")
                try expect(segment.separationRelease == 0.0 && segment.admissionEnergy == e0 && (segment.frictionFrames > 0) == (e0 > 0.0),
                           "piece \(piece): admission books E_AB(x0) \(e0), separation release 0 and frames iff E_AB(x0) > 0: \(segment.admissionEnergy), \(segment.separationRelease), \(segment.frictionFrames)")
                admittedAt = piece
                admissionFrames = segment.frictionFrames
                admissionEnergy = e0
            } else {
                try expect(segment.frictionFrames == 0 && segment.deferredBodyPairs == 1 && (piece > 0 || segment.separationEnergy > 0.0),
                           "piece \(piece): a deferred overlapping pair has E_sep and no friction frame: frames \(segment.frictionFrames), E_sep \(segment.separationEnergy)")
                try expect(sameState(friction, 0, reference, 0) && sameState(friction, 1, reference, 1), "piece \(piece): while deferred friction must not act (bitwise as mu = 0)")
                deferredPieces += 1
                maxSeparation = max(maxSeparation, segment.separationEnergy)
            }
        } else {
            try expect(segment.separationEnergy == 0.0 && segment.deferredBodyPairs == 0, "piece \(piece): an admitted pair stores no E_sep: \(segment.separationEnergy)")
            if segment.frictionFrames > 0 { framePiecesAfter += 1 }
            if piece - admittedAt! >= 120 { break }
        }
    }
    guard let at = admittedAt else { throw TestFailure.assertion("the pair must be admitted within 2.5 s") }
    var sweep = try World(bodies: [
        try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0), airDrag: 1e-2),
        try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0), airDrag: 1e-2),
    ], configuration: withFriction())
    let commands: [Int: WorldLayer] = [2: .front, 8: .normal, 11: .back, 13: .normal]
    var sweepDeferred = 0, sweepFramePieces = 0
    for piece in 0..<(72 * 8) {
        if piece % 8 == 0, let layer = commands[piece / 8] { sweep.setLayer(layer, body: 0) }
        let r = sweep.step(dt: frameDt / 8.0, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.count == 1, "(b) piece \(piece): \(r.stopReason)")
        // Transitions happen only at a piece start, so the committed state is the state of the whole piece.
        if sweep.pairState(0, 1) == .deferred {
            sweepDeferred += 1
            try expect(r.segments[0].frictionFrames == 0, "(b) piece \(piece): a deferred pair must build no friction frame: \(r.segments[0].frictionFrames)")
        } else if r.segments[0].frictionFrames > 0 {
            sweepFramePieces += 1
        }
    }
    try expect(sweepDeferred >= 16 && sweepFramePieces > 0, "(b) the sweep must defer the pair and collide with friction: deferred \(sweepDeferred), frame pieces \(sweepFramePieces)")
    print("W63 deferredPieces=\(deferredPieces) maxEsep=\(maxSeparation) admittedAtPiece=\(at) admissionEnergy=\(admissionEnergy) admissionFrames=\(admissionFrames) framePiecesAfter120=\(framePiecesAfter) | sweep: deferredPieces=\(sweepDeferred) admittedFramePieces=\(sweepFramePieces)")
}

/// Every ledger row of a piece by name (the rows `WorldSegmentDiagnostic.ledgerInput` and `ledgerDissipation` sum).
private func unifiedLedgerRows(_ s: WorldSegmentDiagnostic) -> [(String, Double)] {
    [("externalWork", s.externalWork), ("frictionInputWork", s.frictionInputWork), ("resampleEnergy", s.resampleEnergy),
     ("admissionEnergy", s.admissionEnergy), ("releaseEnergy", s.releaseEnergy), ("separationAdmission", s.separationAdmission),
     ("separationRelease", s.separationRelease), ("gasInputWork", s.gasInputWork), ("handWork", s.handWork),
     ("massOutflowKinetic", s.gas?.massOutflowKinetic ?? 0.0), ("dragDissipation", s.dragDissipation),
     ("materialDissipation", s.materialDissipation), ("frictionDissipation", s.frictionDissipation),
     ("handDissipation", s.handDissipation), ("massAccretionLoss", s.gas?.massAccretionLoss ?? 0.0),
     ("separationDriveWork", s.separationDriveWork), ("retreatHoldDissipation", s.retreatHoldDissipation),
     ("mediumChangeWork", s.medium?.mediumChangeWork ?? 0.0)]
}

/// One fixture's ledger: the residual, the sum of every row and the pieces that both switch a pair state and build friction
/// frames (the combination of friction with pair transitions).
private typealias UnifiedLedger = (residual: Double, rows: [String: Double], transitionFrictionPieces: Int)

/// Energy residual of frames `frames` with the World's one ledger definition: Delta KE + Delta Pi - gravity work +
/// Sum ledgerDissipation - Sum ledgerInput (KE with the current masses, Pi = storedEnergy; gravity work with constant
/// masses, so only for Worlds without gas bodies), and the sum of every row.
private func unifiedLedgerRun(_ world: inout World, frames: ClosedRange<Int>, substeps: Int, gravity: Vec2 = .zero, command: (inout World, Int) -> Void) throws -> UnifiedLedger {
    precondition(gravity == .zero || world.gas.isEmpty, "the gravity work here assumes constant masses")
    let kinetic0 = kineticEnergy(world)
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var dissipation = 0.0, input = 0.0, gravityWork = 0.0
    var rows: [String: Double] = [:]
    var transitionFrictionPieces = 0
    for frame in frames {
        command(&world, frame)
        let start = world.bodies.map(\.kernel.state.positions)
        let step = world.step(dt: frameDt, substeps: substeps, gravity: gravity)
        try expect(step.stopReason.isSuccess, "ledger substeps \(substeps) frame \(frame): \(step.stopReason)")
        if gravity != .zero {
            for (b, body) in world.bodies.enumerated() {
                let g = gravity * world.weightRatio(body: b)
                for (i, inverse) in body.kernel.state.inverseMasses.enumerated() where inverse > 0.0 {
                    gravityWork += Vec2.dot(g, body.kernel.state.positions[i] - start[b][i]) / inverse
                }
            }
        }
        for segment in step.segments {
            dissipation += segment.ledgerDissipation
            input += segment.ledgerInput
            for (name, value) in unifiedLedgerRows(segment) { rows[name, default: 0.0] += value }
            if !segment.pairTransitions.isEmpty && segment.frictionFrames > 0 { transitionFrictionPieces += 1 }
        }
    }
    let residual = kineticEnergy(world) - kinetic0 + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0 - gravityWork + dissipation - input
    return (residual, rows, transitionFrictionPieces)
}

/// Closure of one fixture at 8, 16 and 32 substeps per frame: the residual shrinks at every refinement, and (unless the
/// fixture is marked as a stiff transient) shrinks at first order from 16 to 32 substeps, r(16)/r(32) in [1.5, 2.5]; every
/// row in `matter` exceeds ten times the finest residual (so the fixture exercises it and the ledger would not close
/// without it). The ratio bounds an unbooked row that barely depends on the substeps: it shifts r(16) and r(32) by the same
/// d and moves the ratio toward 1, so d of the same sign cannot exceed about |r(32)| (a first-order r(16) = 2 r(32)
/// leaves the ratio >= 1.5 only for |d| <= |r(32)|).
private func expectUnifiedClosure(_ name: String, _ runs: [UnifiedLedger], matter: [String], firstOrder: Bool = true) throws -> String {
    precondition(runs.count == 3)
    let r = runs.map(\.residual), fine = runs[2]
    let shown = fine.rows.filter { $0.value != 0.0 }.sorted { $0.key < $1.key }
    try expect(r.allSatisfy(\.isFinite) && abs(r[1]) < abs(r[0]) && abs(r[2]) < abs(r[1]), "\(name): the residual must shrink with the substeps: \(r) (rows \(shown))")
    let ratio = r[1] / r[2]
    if firstOrder {
        try expect(ratio >= 1.5 && ratio <= 2.5, "\(name): the residual must shrink at first order from 16 to 32 substeps: \(r), ratio \(ratio) (rows \(shown))")
    }
    for row in matter {
        let value = fine.rows[row] ?? 0.0
        try expect(abs(value) >= 10.0 * abs(fine.residual), "\(name): row \(row) = \(value) must exceed ten times the residual \(fine.residual) (rows \(shown))")
    }
    let values = matter.map { "\($0)=\(fine.rows[$0]!)" }.joined(separator: " ")
    return "\(name): residual(8)=\(r[0]) residual(16)=\(r[1]) residual(32)=\(r[2]) ratio16/32=\(ratio) \(values)"
}

private func testW64FrictionWithHandsLedger() throws {
    // A with B in one ledger: a disc (r 20 mm, zero gravity, drag 1e-2) rests 0.5 h above a window that moves at 0.05 m/s;
    // from frame 1 a grab at its lowest vertex (or a move anchor) pulls it 10 mm into the window and then drags it the other
    // way at 0.1 m/s. The residual Delta KE + Delta Pi + Sum ledgerDissipation - Sum ledgerInput of frames 1 to 12 shrinks
    // at first order over 8, 16 and 32 substeps, and handWork, handDissipation, frictionDissipation and frictionInputWork
    // each exceed ten times it.
    var summary: [String] = []
    for kind in HandKind.allCases {
        func run(substeps: Int) throws -> UnifiedLedger {
            let rest = WindowRectangle(left: -0.2, right: 0.2, bottom: -0.02, top: 0.0)
            let moved = WindowRectangle(left: rest.left + 0.05, right: rest.right + 0.05, bottom: rest.bottom, top: rest.top)
            var configuration = withFriction()
            configuration.windows = [KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.0, rectangle: rest), WindowKeyframe(time: 1.0, rectangle: moved)])]
            let body = try handDisc(center: Vec2(x: 0.0, y: 0.02 + 0.5 * hContact), airDrag: 1e-2)
            var world = try World(bodies: [body], configuration: configuration)
            var anchor = kind == .grab ? handGrabAt(body, vertex: 18) : HandAnchor.move(kernel: body, gravity: gStandard)
            let start = anchor.target
            anchor.target = start - Vec2(x: 0.0, y: 0.01)
            return try unifiedLedgerRun(&world, frames: 1...12, substeps: substeps) { world, frame in
                if frame == 1 { world.beginHand(kind, anchor, body: 0) } else {
                    world.moveHand(kind, to: anchor.target - Vec2(x: 0.1 * Double(frame - 1) * frameDt, y: 0.0), body: 0)
                }
            }
        }
        summary.append(try expectUnifiedClosure("\(kind)", try [8, 16, 32].map { try run(substeps: $0) }, matter: ["handWork", "handDissipation", "frictionDissipation", "frictionInputWork"]))
    }
    print("W64 " + summary.joined(separator: " | "))
}

private func testW65GasMassUpdateWithFrozenFriction() throws {
    // D1 with A: the variable-mass update is at the piece start, before the inertial target, and the friction frames are
    // frozen at the same x0 (lambda from the barrier, independent of the masses). A round on the mole path slides at 0.2
    // m/s on the ground (gravity, no drag, default window friction) while toMax adds mass: on every piece the frames the
    // piece builds are those of the committed x0, and the horizontal momentum after the piece minus the momentum after the
    // piece-start mass update equals h times the friction force implicit Euler applies at x1 (the ground barrier is
    // vertical and the internal forces sum to 0).
    let f = try gasFixture()
    var configuration = withFriction()
    configuration.ground = Ground(y: 0.0)
    var kernel = try gasKernel(f, frame: .normal, velocities: nil, drag: false)
    kernel = translated(kernel, by: Vec2(x: 0.0, y: 0.5 * hContact - kernel.state.positions.map(\.y).min()!))
    kernel.state.velocities = kernel.state.velocities.map { _ in Vec2(x: 0.2, y: 0.0) }
    var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [f.ratio])
    world.setGasSettings(WorldGasSettings())
    world.registerGas(body: 0, registration: f.registration, molePath: true)
    world.gasRamp(body: 0, to: .maximum)
    var worst = 0.0
    var framePieces = 0
    var massRange = (Double.infinity, 0.0)
    var accretion = 0.0
    for piece in 0..<72 {
        let before = world
        var probe = before
        _ = probe.applyGasMassUpdate()
        let frames = before.frictionFrames(x0: before.bodies.map(\.kernel.state.positions), external: before.committedExternal)
        let r = world.step(dt: hSegment, substeps: 1, gravity: gasGravity)
        try expect(r.stopReason.isSuccess && r.segments.count == 1, "piece \(piece): \(r.stopReason)")
        try expect(r.segments[0].frictionFrames == frames.count, "piece \(piece): the piece's frames must be those of the committed x0: \(r.segments[0].frictionFrames) vs \(frames.count)")
        let layout = world.makeLayout(bodyIndices: [0], external: world.committedExternal)
        let positions = world.islandPositions(layout: layout, bodyPositions: world.bodies.map(\.kernel.state.positions), external: world.committedExternal)
        var force = 0.0, scale = 0.0
        for row in world.islandFrictionRows(frames, layout: layout, h: hSegment) {
            let s = row.slip(positions: positions)
            let sign: Double = s > 0.0 ? 1.0 : (s < 0.0 ? -1.0 : 0.0)
            force -= row.mu * row.frame.normalForce * SmoothCoulomb.f1(abs(s), epsilon: row.epsilon) * sign * row.frame.tangent.x
            scale += row.mu * row.frame.normalForce
        }
        if frames.isEmpty { continue }
        framePieces += 1
        let impulse = momentumNow(world).x - momentumNow(probe).x
        worst = max(worst, abs(impulse - hSegment * force) / (hSegment * scale))
        let mass = HandAnchor.inertialMass(world.bodies[0].kernel)
        massRange = (min(massRange.0, mass), max(massRange.1, mass))
        accretion += r.segments[0].gas?.massAccretionLoss ?? 0.0
    }
    try expect(framePieces >= 20 && massRange.1 >= 1.2 * massRange.0 && accretion > 0.0, "the fixture must slide with friction while the mass grows: \(framePieces) pieces, mass \(massRange), worst \(worst)")
    try expect(worst <= 1e-8, "momentum after the piece-start mass update must change by h F_friction(x1): worst relative \(worst)")
    print("W65 framePieces=\(framePieces) inertialMass=\(massRange.0)...\(massRange.1) accretionLoss=\(accretion) worstImpulseRel=\(worst) endVx=\(centroidVelocity(world.bodies[0].kernel.state).x)")
}

private func testW66PieceStartOrder() throws {
    // The fixed order at a piece start (World.advanceSegment): gas input and variable-mass update, end fill, hand terms,
    // pair transitions, inertial target, seed, friction frames. A round gas body (restored at 1.3 n_std, open nozzle, zero
    // gravity, moving at 0.05 m/s) and a disc 0.5 h from its right side, default friction. (i) The disc is in the back layer; in one frame it
    // returns to the normal layer and the round gets toMax (auto tie event): the first piece defers and admits the pair
    // with E_AB(x0), books the accretion loss KE0 (1 - 1/r) of the committed velocities, and builds the cross frames of
    // the just admitted pair (the frames of x0 after the transitions). (ii) The same commands in the other order commit
    // bitwise the same states and rows for 12 pieces. (iii) Both normal and touching; in one frame the disc goes to the
    // front layer and the round gets toMax: the first piece books -E_AB(x0), builds no frame and advances.
    let f = try gasFixture()
    let roundKernel = try gasKernel(f, frame: .normal, velocities: nil, drag: false)
    var round = roundKernel
    round.state.velocities = round.state.velocities.map { _ in Vec2(x: 0.0, y: 0.05) }
    let right = round.state.positions.max { $0.x < $1.x }!
    let disc = try layerDisc(center: Vec2(x: right.x + 0.02 + 0.5 * hContact, y: right.y))
    // Known slow-tail fixture (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 5.2): the admission piece
    // (i) converges linearly (q about 0.72) in 46 outer iterations and must not split, so the gate takes the cap C = 64
    // itself (at C = 32 it splits to depth 3); the first piece's outer count is printed.
    func world(layers: [WorldLayer]) throws -> World {
        var configuration = withFriction()
        configuration.outerIterationCap = 64
        var w = try World(bodies: [round, disc], configuration: configuration, weightRatios: [f.ratio, 1.0], layers: layers)
        w.setGasSettings(WorldGasSettings())
        // Restored at 1.3 n_std (archive path): the first piece's mass update takes the phase-2 standard mass to M(n0).
        w.registerGas(body: 0, registration: f.registration, tied: false, standardRatio: 1.3)
        return w
    }
    var first = try world(layers: [.normal, .back])
    let e0 = first.bodyPairEnergy(0, 1, positions: first.bodies.map(\.kernel.state.positions))
    var probe = first
    let expectedLoss = probe.applyGasMassUpdate()
    first.gasRamp(body: 0, to: .maximum)
    first.setLayer(.normal, body: 1)
    var afterTransitions = first
    _ = afterTransitions.advancePairStates(x0: first.bodies.map(\.kernel.state.positions), frames: first.committedExternal)
    let expectedFrames = afterTransitions.frictionFrames(x0: first.bodies.map(\.kernel.state.positions), external: first.committedExternal)
    var second = try world(layers: [.normal, .back])
    second.setLayer(.normal, body: 1)
    second.gasRamp(body: 0, to: .maximum)
    var rows: [String] = []
    for piece in 0..<12 {
        let r = first.step(dt: hSegment, substeps: 1, gravity: .zero)
        let q = second.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && q.stopReason.isSuccess && r.segments.count == 1 && q.segments.count == 1, "(i) piece \(piece): \(r.stopReason) / \(q.stopReason)")
        let s = r.segments[0], t = q.segments[0]
        if piece == 0 {
            let loss = s.gas?.massAccretionLoss ?? 0.0
            try expect(s.pairTransitions.map { "\($0.from)->\($0.to)" } == ["excluded->deferred", "deferred->admitted"] && s.admissionEnergy == e0 && e0 > 0.0,
                       "(i) the first piece must defer and admit the pair with E_AB(x0) \(e0): \(s.pairTransitions) \(s.admissionEnergy)")
            try expect(expectedLoss.loss > 1e-6 && abs(loss - expectedLoss.loss) <= 1e-12 * expectedLoss.loss,
                       "(i) accretion loss of the committed velocities: \(loss) vs \(expectedLoss.loss)")
            try expect(first.gas.events.contains { $0.kind == .autoTie && $0.time == 0.0 }, "(i) toMax on the open nozzle must tie it first")
            let cross = expectedFrames.filter { $0.kind == .cross }.count
            try expect(cross > 0 && s.frictionFrames == expectedFrames.count, "(i) the admission piece must build the frames of x0 after the transitions: \(s.frictionFrames) vs \(expectedFrames.count) (cross \(cross))")
            rows.append("admission E_AB=\(e0) loss=\(loss) frames=\(s.frictionFrames) cross=\(cross) cap=\(first.configuration.outerIterationCap) maxOuter=\(s.maximumOuterIterations)")
        }
        try expect(stateHash(first) == stateHash(second) && s.pairTransitions == t.pairTransitions && s.frictionFrames == t.frictionFrames
                   && s.ledgerInput.bitPattern == t.ledgerInput.bitPattern && s.ledgerDissipation.bitPattern == t.ledgerDissipation.bitPattern,
                   "(ii) piece \(piece): the command order must not matter")
    }
    var third = try world(layers: [.normal, .normal])
    let x0 = third.bodies.map(\.kernel.state.positions)
    let release = third.bodyPairEnergy(0, 1, positions: x0)
    let thirdFrames = frameKinds(third)[.cross, default: 0]
    third.setLayer(.front, body: 1)
    third.gasRamp(body: 0, to: .maximum)
    let r = third.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(r.stopReason.isSuccess && r.segments.count == 1, "(iii) \(r.stopReason)")
    let s = r.segments[0]
    try expect(thirdFrames > 0 && s.releaseEnergy == -release && release > 0.0 && s.frictionFrames == 0 && (s.gas?.massAccretionLoss ?? 0.0) > 1e-6,
               "(iii) exclusion in contact: release \(s.releaseEnergy) vs \(-release), frames \(s.frictionFrames) (before \(thirdFrames))")
    rows.append("exclusion release=\(s.releaseEnergy) framesBefore=\(thirdFrames) framesInPiece=\(s.frictionFrames)")
    print("W66 " + rows.joined(separator: " | ") + " | orderIndependent12=true")
}

/// W67 (d), (e): a square fan (side 50 mm, 40 boundary vertices, 41 g) rests under gravity on two coincident windows of
/// sharp corners, W1 in the normal layer and W2 in the back layer, that rise at 1 mm/s from t = 0 (30 settling frames
/// before the ledger). At the start of ledger frame 1 the top edge grows by 1 um, so its split goes from 40 to 41 pieces
/// (a re-split, `resampleEnergy`); with `carry` both windows also translate at `carry` m/s from then on, and friction
/// drags the square along. Frame 2 moves the square to the back layer (W1 released with -E_W1(x0), W2 admitted with
/// E_W2(x0), the same geometry, so the forces do not jump) and frame 3 moves it back. Ledger frames 1 to 12.
private func coincidentWindowsRun(carry: Double, substeps: Int) throws -> UnifiedLedger {
    var world = try coincidentWindowsWorld(carry: carry, substeps: substeps)
    return try unifiedLedgerRun(&world, frames: 1...12, substeps: substeps, gravity: Vec2(x: 0.0, y: -9.81), command: coincidentWindowsCommand)
}

/// The layer commands of the coincident-window ledger frames.
private func coincidentWindowsCommand(_ world: inout World, _ frame: Int) {
    if frame == 2 { world.setLayer(.back, body: 0) }
    if frame == 3 { world.setLayer(.normal, body: 0) }
}

/// The coincident-window World after its 30 settling frames at `substeps` per frame (the start of ledger frame 1).
private func coincidentWindowsWorld(carry: Double, substeps: Int) throws -> World {
    let settle = 30
    let still = Double(settle) * frameDt
    let rise = 1e-3
    func keyframe(_ frame: Int, grow: Double) -> WindowKeyframe {
        let t = Double(frame) * frameDt
        return WindowKeyframe(time: still + t, rectangle: WindowRectangle(left: -0.1 + carry * t, right: 0.1 + carry * t + grow, bottom: -0.02, top: rise * (still + t)))
    }
    let keyframes = [WindowKeyframe(time: 0.0, rectangle: WindowRectangle(left: -0.1, right: 0.1, bottom: -0.02, top: 0.0)), keyframe(0, grow: 0.0), keyframe(1, grow: 1e-6), keyframe(12, grow: 1e-6)]
    var configuration = withFriction()
    configuration.windows = [KinematicWindow(radius: 0.0, keyframes: keyframes), KinematicWindow(radius: 0.0, keyframes: keyframes, layer: .back)]
    let square = try squareKernel(corner: Vec2(x: -0.025, y: 0.5 * hContact), side: 0.05, perSide: 10, mu: 600.0, mass: 1e-3, tau: 0.04)
    var world = try World(bodies: [square], configuration: configuration)
    let gravity = Vec2(x: 0.0, y: -9.81)
    for frame in 0..<settle {
        let r = world.step(dt: frameDt, substeps: substeps, gravity: gravity)
        try expect(r.stopReason.isSuccess, "settle frame \(frame): \(r.stopReason)")
    }
    let splits = [1, 2].map { configuration.windows[0].splitCounts(interval: $0, spacing: configuration.kinematicQuadratureSpacing).max()! }
    try expect(splits == [40, 41], "the top and bottom edges must go from 40 to 41 pieces at the ledger start: \(splits)")
    return world
}

/// W67 (e) piece by piece (integration of the boundary drag, the RX16 gap of the ACD full red run): the carried fixture
/// at `substeps` per frame, advanced one piece per `step` call. Before every piece the frames are those the World freezes
/// at x0 (a probe copy takes the piece-start external geometry W0 with this piece's window split and the pair
/// transitions of `advancePairStates`, then `frictionFrames`); after it, every frame's slip s = t . Sum_k c_k (x1_k -
/// x0_k), with x1 of the committed bodies and the window nodes at W1, gives the independent dissipation
/// mu lambda f1(|s|; v_eps h) |s| (P3ContactMath `SmoothCoulomb`). Returns the worst |frictionDissipation - independent|
/// relative to the independent value of the piece (pieces whose independent value is 0 must book exactly 0), the pieces
/// with frames, those that also switch a pair state and the smallest independent value among them.
private func carriedFrictionPieces(substeps: Int) throws -> (worst: Double, framePieces: Int, transitionPieces: Int, transitionMinimum: Double, total: Double) {
    var world = try coincidentWindowsWorld(carry: 0.1, substeps: substeps)
    let h = frameDt / Double(substeps)
    let epsilon = world.configuration.frictionCreepSpeed * h
    var worst = 0.0, framePieces = 0, transitionPieces = 0, transitionMinimum = Double.infinity, total = 0.0
    for frame in 1...12 {
        coincidentWindowsCommand(&world, frame)
        for piece in 0..<substeps {
            var probe = world
            let x0 = probe.bodies.map(\.kernel.state.positions)
            let intervals = probe.configuration.windows.map { $0.interval(at: probe.time + 0.5 * h) }
            let frames0 = probe.externalFrames(offsets: probe.obstacleOffsets, time: probe.time, intervals: intervals)
            _ = probe.advancePairStates(x0: x0, frames: frames0)
            let frames = probe.frictionFrames(x0: x0, external: frames0)
            let r = world.step(dt: h, substeps: 1, gravity: Vec2(x: 0.0, y: -9.81))
            try expect(r.stopReason.isSuccess && r.segments.count == 1, "(e) frame \(frame) piece \(piece): \(r.stopReason)")
            let s = r.segments[0]
            try expect(s.frictionFrames == frames.count, "(e) frame \(frame) piece \(piece): the piece must freeze the frames of x0 after the transitions: \(s.frictionFrames) vs \(frames.count)")
            let frames1 = world.committedExternal
            var independent = 0.0
            for f in frames {
                var relative = Vec2.zero
                for k in f.owners.indices {
                    let x1 = f.owners[k] >= 0 ? world.bodies[f.owners[k]].kernel.state.positions[f.indices[k]] : frames1[-1 - f.owners[k]].nodes[f.indices[k]]
                    relative += (x1 - f.startPositions[k]) * f.coefficients[k]
                }
                let slip = abs(Vec2.dot(f.tangent, relative))
                independent += f.mu * f.normalForce * SmoothCoulomb.f1(slip, epsilon: epsilon) * slip
            }
            let difference = abs(s.frictionDissipation - independent)
            worst = max(worst, independent > 0.0 ? difference / independent : (difference == 0.0 ? 0.0 : .infinity))
            total += independent
            if frames.isEmpty { continue }
            framePieces += 1
            if !s.pairTransitions.isEmpty {
                transitionPieces += 1
                transitionMinimum = min(transitionMinimum, independent)
            }
        }
    }
    return (worst, framePieces, transitionPieces, transitionMinimum, total)
}

private func testW67UnifiedLedger() throws {
    // The one ledger definition (WorldSegmentDiagnostic.ledgerInput and ledgerDissipation) over the rows of all batches,
    // 8, 16 and 32 substeps: (a) the C9 transition sequence (separation potential on and off; zero gravity) with default
    // balloon friction switched on, although its only collision (frame 1) lies before the ledger window, so no friction
    // frame falls inside it; (b) a round on the mole path coasting at 1 m/s gets toMax (accretion loss) and (c) from the
    // max keyframe toStandard (outflow kinetic energy), 12 frames each, zero gravity; (d) the square on the coincident
    // rising windows (`coincidentWindowsRun`, gravity): the release and admission of a window pair, the external work of
    // the rising window and the re-split jump; (e) the same with the windows carrying the square at 0.1 m/s, so friction
    // slides it while both transitions happen (their pieces build friction frames). The residual shrinks (at first order
    // except in (d), whose residual is the stiff barrier transient of the re-split and shrinks only slowly) and the named
    // rows exceed ten times it.
    func layerRun(substeps: Int) throws -> UnifiedLedger {
        var world = try World(bodies: [
            try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0), airDrag: 1e-2),
            try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0), airDrag: 1e-2),
        ], configuration: withFriction())
        let commands: [Int: WorldLayer] = [2: .front, 8: .normal, 11: .back, 13: .normal]
        let first = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(first.stopReason.isSuccess && first.segments.contains { $0.frictionFrames > 0 }, "(a) frame 1 must collide with friction")
        return try unifiedLedgerRun(&world, frames: 2...72, substeps: substeps) { world, frame in
            if let layer = commands[frame] { world.setLayer(layer, body: 0) }
        }
    }
    let f = try gasFixture()
    func gasRun(frame: AssetFrame, target: WorldGasTarget, substeps: Int) throws -> UnifiedLedger {
        var kernel = try gasKernel(f, frame: frame, velocities: nil, drag: true)
        kernel.state.velocities = kernel.state.velocities.map { _ in Vec2(x: 1.0, y: 0.0) }
        var world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [f.ratio])
        world.setGasSettings(WorldGasSettings())
        world.registerGas(body: 0, registration: f.registration, molePath: true)
        // A first frame takes the Kernel masses to M(n0) (the fixture starts from the phase-2 standard mass), as in GS13.
        _ = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        return try unifiedLedgerRun(&world, frames: 1...12, substeps: substeps) { world, frame in
            if frame == 1 { world.gasRamp(body: 0, to: target) }
        }
    }
    let substeps = [8, 16, 32]
    let carried = try substeps.map { try coincidentWindowsRun(carry: 0.1, substeps: $0) }
    try expect(carried.allSatisfy { $0.transitionFrictionPieces >= 2 }, "(e) both transition pieces must build friction frames: \(carried.map(\.transitionFrictionPieces))")
    // (e) piece by piece at 32 substeps: the booked frictionDissipation of every piece equals the independent value of its
    // frozen frames and displacement to 1e-9 relative, and both transition pieces carry at least 1e-3 of the mean piece
    // dissipation, so a row missing on them fails here (the closure alone passes it: the missing amount shrinks at first
    // order with the substeps, gap RX16 of the ACD full red run).
    let pieces = try carriedFrictionPieces(substeps: 32)
    let meanPiece = pieces.total / Double(pieces.framePieces)
    try expect(pieces.transitionPieces >= 2 && pieces.transitionMinimum >= 1e-3 * meanPiece,
               "(e) both transition pieces must build friction frames that dissipate: \(pieces.transitionPieces) pieces, smallest \(pieces.transitionMinimum) J (mean \(meanPiece) J)")
    try expect(pieces.worst <= 1e-9, "(e) frictionDissipation of every piece must equal the independent value of its frozen frames: worst relative \(pieces.worst)")
    let summary = [
        try expectUnifiedClosure("layers", try substeps.map { try layerRun(substeps: $0) }, matter: ["separationAdmission", "separationRelease"]),
        try expectUnifiedClosure("toMax", try substeps.map { try gasRun(frame: .normal, target: .maximum, substeps: $0) }, matter: ["gasInputWork", "massAccretionLoss"]),
        try expectUnifiedClosure("toStandard", try substeps.map { try gasRun(frame: .max, target: .standard, substeps: $0) }, matter: ["gasInputWork", "massOutflowKinetic"]),
        try expectUnifiedClosure("windows", try substeps.map { try coincidentWindowsRun(carry: 0.0, substeps: $0) }, matter: ["releaseEnergy", "admissionEnergy", "externalWork", "resampleEnergy"], firstOrder: false),
        try expectUnifiedClosure("carried", carried, matter: ["frictionDissipation", "frictionInputWork"]) + " transitionFrictionPieces=\(carried[2].transitionFrictionPieces)"
            + " perPiece32: framePieces=\(pieces.framePieces) transitionPieces=\(pieces.transitionPieces) transitionMinimum=\(pieces.transitionMinimum) meanPiece=\(meanPiece) total=\(pieces.total) worstRel=\(pieces.worst)",
    ]
    print("W67 " + summary.joined(separator: " | "))
}

// MARK: Boundary drag gates BM1-BM16, BM22, BM23 (docs/handoff/v2-boundary-drag-design-2026-09-24.md sections 8 and A.3)

private let bfdShapes = ["round", "notes", "donut", "heart", "bunny", "treble", "rabbit-cookie"]
private let bfdH = 1.0 / 240.0

/// A real asset as in the dynamics runners: 271 face construction, knot distance rows only, the 1.x standard inertial mass
/// over the latex area shares, C = 0.5 rho 0.47 A_normal, tau 0.04, fill of the keyframe, then `drag` applied as the World
/// would (nil keeps phi_f = 0 of the bare Kernel).
private struct StandardBody {
    var kernel: Kernel
    let asset: ProbeAsset
    let dragC: Double
    let inertial: Double
    let ratio: Double
    var masses: [Double] { kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 } }
}

private func standardBody(_ name: String, frame: AssetFrame = .normal, drag: BoundaryDragConfiguration? = .standard) throws -> StandardBody {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/\(name)-standard-mass.json"))) as! [String: Any]
    func number(_ key: String) -> Double { (json[key] as! NSNumber).doubleValue }
    let inertial = number("inertial_mass_kg")
    let dragC = 0.5 * number("default_air_density_kg_m3") * 0.47 * number("normal_net_area_m2")
    let asset = try loadAsset(name)
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    var state = asset.makeMaterialState(frame: frame)
    state.previousPositions = state.positions
    for vertex in state.inverseMasses.indices { state.inverseMasses[vertex] *= latexMass / inertial }
    state.velocities = Array(repeating: .zero, count: state.positions.count)
    var kernel = try Kernel(state: state, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: dragC, materialRelaxationTime: 0.04))
    kernel.setFill(frame == .deflated ? 0.0 : (frame == .normal ? 0.5 : 1.0))
    try drag?.apply(to: &kernel)
    return StandardBody(kernel: kernel, asset: asset, dragC: dragC, inertial: inertial, ratio: number("weight_to_inertia_ratio"))
}

/// BFD only (no low-speed terms) with the given lambda and kappa_t.
private func cubicDrag(lambda: Double = 1.0, kappa: Double = 0.02, share: Double = 1.0) -> BoundaryDragConfiguration {
    BoundaryDragConfiguration(formDragShare: share, leewardFraction: lambda, tangentialRatio: kappa, viscousNormalSpeed: 0.0, viscousTangentialSpeed: 0.0, rotationalDampingRate: 0.0)
}

private func massCenter(_ x: [Vec2], _ masses: [Double]) -> Vec2 {
    var sum = Vec2.zero
    var total = 0.0
    for (p, m) in zip(x, masses) where m > 0.0 { sum += p * m; total += m }
    return sum / total
}

/// -grad D (formDragEvaluation) at x = x0 + h v(i): net force, torque about the x0 mass centroid, energy and gradient.
private func bfdResponse(_ kernel: Kernel, x0: [Vec2], h: Double = bfdH, velocity: (Int) -> Vec2) -> (force: Vec2, torque: Double, energy: Double, gradient: [Vec2]) {
    let x = x0.indices.map { x0[$0] + velocity($0) * h }
    let evaluation = kernel.formDragEvaluation(positions: x, substepStart: x0, h: h)
    let c = massCenter(x0, kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 })
    var force = Vec2.zero
    var torque = 0.0
    for i in x0.indices {
        force = force - evaluation.gradient[i]
        torque -= Vec2.cross(x0[i] - c, evaluation.gradient[i])
    }
    return (force, torque, evaluation.energy, evaluation.gradient)
}

/// Independent evaluation of the design 2.2 and A.1.2 potential from the outer ring at x0 (orientation of x0, outward
/// normal (dy, -dx) for a counter-clockwise ring): energy, gradient, the cubic part of the energy and the per-end-point
/// data (vertex, n, a).
private func bfdReference(ring: [Int], x0: [Vec2], x: [Vec2], beta: Double, lambda: Double, kappa: Double, vn: Double, vt: Double, h: Double, free: [Bool]) -> (energy: Double, cubic: Double, gradient: [Vec2]) {
    var area = 0.0
    for k in ring.indices { area += Vec2.cross(x0[ring[k]], x0[ring[(k + 1) % ring.count]]) }
    let sign = area >= 0.0 ? 1.0 : -1.0
    var energy = 0.0, cubic = 0.0
    var gradient = Array(repeating: Vec2.zero, count: x.count)
    for k in ring.indices {
        let i = ring[k], j = ring[(k + 1) % ring.count]
        let d = x0[j] - x0[i]
        let length = d.length
        if length < 1e-12 { continue }
        let n = Vec2(x: d.y, y: -d.x) * (sign / length)
        let t = Vec2(x: -n.y, y: n.x)
        let a = 0.5 * beta * length
        for p in [i, j] where free[p] {
            let r = x[p] - x0[p]
            let sn = Vec2.dot(n, r), st = Vec2.dot(t, r)
            let w = sn > 0.0 ? 1.0 : lambda
            let c = a / (3.0 * h * h) * (w * abs(sn) * sn * sn + kappa * abs(st) * st * st)
            cubic += c
            energy += c + a / (2.0 * h) * (vn * sn * sn + vt * st * st)
            gradient[p] += n * (a / (h * h) * w * abs(sn) * sn + a / h * vn * sn) + t * (a / (h * h) * kappa * abs(st) * st + a / h * vt * st)
        }
    }
    return (energy, cubic, gradient)
}

/// Drag blocks of the K0 diagonal: (xx, yy, xy) per particle of `makeGlobalEnergySystem` with minus without drag.
private func dragBlocks(_ kernel: Kernel, positions: [Vec2], substepStart: [Vec2], h: Double) -> (blocks: [(Double, Double, Double)], system: GlobalEnergySystem) {
    let dofByParticle = positions.indices.map { kernel.state.inverseMasses[$0] > 0.0 ? 2 * $0 : -1 }
    func system(_ drag: Bool) -> GlobalEnergySystem {
        kernel.makeGlobalEnergySystem(
            positions: positions, inertialTarget: positions, substepStart: substepStart, h: h, dofByParticle: dofByParticle,
            dofCount: 2 * positions.count, areaCoupling: .sharedCavity, selfContact: .disabled, selfContactKappas: nil,
            shapeEnergy: .compressionResistant, includeDrag: drag
        )
    }
    let with = system(true), without = system(false)
    let blocks = positions.indices.map { p -> (Double, Double, Double) in
        (with.baseDiagonal[2 * p] - without.baseDiagonal[2 * p], with.baseDiagonal[2 * p + 1] - without.baseDiagonal[2 * p + 1], with.dragOffDiagonal[p])
    }
    return (blocks, with)
}

/// Random per-vertex velocities (0.2 to 3 m/s, random direction) whose normal and tangential components on both outer
/// edges of every end point are at least `floor` times h (design BM1: at least 100 difference steps from s = 0).
private func separatedVelocities(_ kernel: Kernel, random: inout LCG, h: Double, floor: Double) -> [Vec2] {
    var normals = Array(repeating: [Vec2](), count: kernel.state.positions.count)
    kernel.forEachFormDragEndPoint(substepStart: kernel.state.positions) { vertex, normal, _ in normals[vertex].append(normal) }
    return kernel.state.positions.indices.map { p in
        while true {
            let speed = 0.2 + 2.8 * random.next(), angle = 2.0 * Double.pi * random.next()
            let v = Vec2(x: cos(angle), y: sin(angle)) * speed
            if normals[p].allSatisfy({ abs(Vec2.dot($0, v)) * h >= floor && abs(Vec2.cross($0, v)) * h >= floor }) { return v }
        }
    }
}

private func testBM1FormDragDerivatives() throws {
    // (a, b) One end point: energy, gradient and the full 2x2 Hessian against central differences, and the closed forms
    // D h^2/a and grad D h^2/a at two h. (c) Whole outer ring through the Kernel (round, notes, bunny): energy against the
    // gradient, and the K0 blocks (makeGlobalEnergySystem with minus without drag, xy from dragOffDiagonal) against the
    // central difference of the gradient, with the off-particle blocks zero.
    var random = LCG(state: 2026092401)
    var worstGradient = 0.0, worstHessian = 0.0, worstClosed = 0.0
    for lambda in [0.0, 0.4, 1.0] {
        for kappa in [0.0, 0.02] {
            for h in [1.0 / 240.0, 1.0 / 480.0] {
                for _ in 0..<20 {
                    let angle = 2.0 * Double.pi * random.next()
                    let n = Vec2(x: cos(angle), y: sin(angle)), t = Vec2(x: -sin(angle), y: cos(angle))
                    let a = 1e-3 * (0.5 + random.next())
                    func component() -> Double { let s = (0.2 + 2.8 * random.next()) * h; return random.next() < 0.5 ? -s : s }
                    let r = n * component() + t * component()
                    func evaluate(_ p: Vec2) -> QuadraticAirDragEvaluation {
                        BoundaryFormDrag.evaluate(relative: p, normal: n, weight: a, lambda: lambda, kappa: kappa, viscousNormal: 0.0, viscousTangential: 0.0, h: h)
                    }
                    let e = evaluate(r)
                    let step = 1e-5 * r.length
                    let ex = Vec2(x: step, y: 0.0), ey = Vec2(x: 0.0, y: step)
                    let fd = Vec2(x: (evaluate(r + ex).energy - evaluate(r - ex).energy) / (2.0 * step), y: (evaluate(r + ey).energy - evaluate(r - ey).energy) / (2.0 * step))
                    worstGradient = max(worstGradient, (fd - e.gradient).length / e.gradient.length)
                    let cx = (evaluate(r + ex).gradient - evaluate(r - ex).gradient) / (2.0 * step)
                    let cy = (evaluate(r + ey).gradient - evaluate(r - ey).gradient) / (2.0 * step)
                    let scale = max(abs(e.hxx) + abs(e.hyy) + abs(e.hxy), a * r.length / (h * h))
                    worstHessian = max(worstHessian, max(abs(cx.x - e.hxx), abs(cy.y - e.hyy), abs(cx.y - e.hxy), abs(cy.x - e.hxy)) / scale)
                    let sn = Vec2.dot(n, r), st = Vec2.dot(t, r)
                    let w = sn > 0.0 ? 1.0 : lambda
                    let closedEnergy = (w * abs(sn) * sn * sn + kappa * abs(st) * st * st) / 3.0
                    let closedGradient = n * (w * abs(sn) * sn) + t * (kappa * abs(st) * st)
                    worstClosed = max(worstClosed, abs(e.energy * h * h / a - closedEnergy) / closedEnergy, (e.gradient * (h * h / a) - closedGradient).length / closedGradient.length)
                }
            }
        }
    }
    try expect(worstGradient <= 1e-6 && worstHessian <= 1e-6, "end point: FD gradient \(worstGradient), Hessian \(worstHessian)")
    try expect(worstClosed <= 1e-12, "end point closed forms D h^2/a and grad D h^2/a: \(worstClosed)")
    var ringGradient = 0.0, ringHessian = 0.0, ringCross = 0.0
    for (shape, lambda, kappa) in [("round", 1.0, 0.02), ("notes", 0.4, 0.02), ("bunny", 0.0, 0.0)] {
        let body = try standardBody(shape, drag: cubicDrag(lambda: lambda, kappa: kappa))
        let kernel = body.kernel
        let x0 = kernel.state.positions
        let h = bfdH
        let delta = 1e-7
        let velocities = separatedVelocities(kernel, random: &random, h: h, floor: 100.0 * delta)
        let x = x0.indices.map { x0[$0] + velocities[$0] * h }
        let base = kernel.formDragEvaluation(positions: x, substepStart: x0, h: h)
        let blocks = dragBlocks(kernel, positions: x, substepStart: x0, h: h).blocks
        let ring = kernel.formDragOuterRing
        let neighbours = Dictionary(uniqueKeysWithValues: ring.indices.map { (ring[$0], [ring[($0 + 1) % ring.count], ring[($0 + ring.count - 1) % ring.count]]) })
        for p in ring {
            for axis in 0..<2 {
                var plus = x, minus = x
                let d = axis == 0 ? Vec2(x: delta, y: 0.0) : Vec2(x: 0.0, y: delta)
                plus[p] += d
                minus[p] -= d
                let ePlus = kernel.formDragEvaluation(positions: plus, substepStart: x0, h: h)
                let eMinus = kernel.formDragEvaluation(positions: minus, substepStart: x0, h: h)
                let analytic = axis == 0 ? base.gradient[p].x : base.gradient[p].y
                ringGradient = max(ringGradient, abs((ePlus.energy - eMinus.energy) / (2.0 * delta) - analytic) / base.gradient[p].length)
                let column = (ePlus.gradient[p] - eMinus.gradient[p]) / (2.0 * delta)
                let block = blocks[p]
                let expected = axis == 0 ? Vec2(x: block.0, y: block.2) : Vec2(x: block.2, y: block.1)
                let scale = abs(block.0) + abs(block.1) + abs(block.2)
                ringHessian = max(ringHessian, (column - expected).length / scale)
                for q in neighbours[p]! { ringCross = max(ringCross, ((ePlus.gradient[q] - eMinus.gradient[q]) / (2.0 * delta)).length / scale) }
            }
        }
    }
    try expect(ringGradient <= 1e-6, "ring: energy FD against the gradient \(ringGradient)")
    try expect(ringHessian <= 1e-6 && ringCross <= 1e-6, "ring: K0 blocks against FD of the gradient \(ringHessian), cross-particle \(ringCross)")
    print("BM1 endPoint fdGradient=\(worstGradient) fdHessian=\(worstHessian) closed=\(worstClosed) ring fdGradient=\(ringGradient) k0Blocks=\(ringHessian) crossBlocks=\(ringCross)")
}

private func testBM2StaticZero() throws {
    // r = 0: the cubic end-point term, the Kernel BFD of the seven assets (energy and gradient) and its K0 blocks are 0
    // bitwise. A World started from the round keyframes: boundaryDrag nil (bare Kernels, phi_f = 0) and .decision270 are
    // bitwise equal; the World default .standard stays within 1e-12 relative of them where the keyframe is at rest (its
    // own motion at rounding level). Where the keyframe moves (deflated, max), the difference must lie between 1e-3 and 1
    // times the free-particle response T^2 max_i |F_i| / m_i to the drag forces of the observed motion (review M5).
    let zero = BoundaryFormDrag.evaluate(relative: .zero, normal: Vec2(x: 0.6, y: 0.8), weight: 1e-3, lambda: 1.0, kappa: 0.02, viscousNormal: 0.0, viscousTangential: 0.0, h: bfdH)
    try expect(zero.energy == 0.0 && zero.gradient == .zero && zero.hxx == 0.0 && zero.hxy == 0.0 && zero.hyy == 0.0, "end point at r = 0 must be 0")
    for shape in bfdShapes {
        let body = try standardBody(shape, drag: cubicDrag())
        let x0 = body.kernel.state.positions
        let e = body.kernel.formDragEvaluation(positions: x0, substepStart: x0, h: bfdH)
        let blocks = dragBlocks(body.kernel, positions: x0, substepStart: x0, h: bfdH).blocks
        try expect(e.energy == 0.0 && e.gradient.allSatisfy { $0 == .zero } && blocks.allSatisfy { $0.0 == 0.0 && $0.1 == 0.0 && $0.2 == 0.0 }, "\(shape): r = 0 must give 0")
    }
    var lines: [String] = []
    for frame in [AssetFrame.deflated, .normal, .max] {
        let bare = try standardBody("round", frame: frame, drag: nil).kernel
        var trajectory: [[Vec2]] = []
        func run(_ drag: BoundaryDragConfiguration?) throws -> World {
            var world = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: drag))
            trajectory = [world.bodies[0].kernel.state.positions]
            for _ in 0..<6 {
                let result = world.step(gravity: .zero)
                try expect(result.stopReason.isSuccess, "rest \(frame): \(result.stopReason)")
                trajectory.append(world.bodies[0].kernel.state.positions)
            }
            return world
        }
        let plain = try run(nil), isotropic = try run(.decision270), standard = try run(.standard)
        let standardTrajectory = trajectory
        try expect(stateSnapshot(plain) == stateSnapshot(isotropic), "\(frame): phi_f = 0 must equal the bare Kernels bitwise")
        let a = standard.bodies[0].kernel.state.positions, b = isotropic.bodies[0].kernel.state.positions
        let size = bounds(b).upper.x - bounds(b).lower.x
        func largest(_ p: [Vec2], _ q: [Vec2]) -> Double { zip(p, q).reduce(0.0) { max($0, ($1.0 - $1.1).length) } }
        let difference = largest(a, b) / size
        let motion = largest(b, bare.state.positions)
        // Design BM2 assumes a state at rest; a keyframe that is not an equilibrium moves (rest motion) and the BFD then acts
        // as a real drag on that motion, so the 1e-12 criterion applies only where the motion itself is at rounding level.
        try expect(motion > 1e-9 || difference <= 1e-12, "\(frame): the World default at rest differs from phi_f = 0 by \(difference) of the width (rest motion \(motion) m)")
        if motion > 1e-9 {
            // Review M5, (i): for a small perturbation of M x'' + K x = f with K >= 0, ||dx(T)||_M <= T^2 max_t
            // ||dF(t)||_{M^-1}. dF is bounded by |F_default| + |F_270| per particle, both evaluated per frame on the observed
            // motion and independently of the Kernel (bfdReference with the default low-speed terms plus D_w from
            // rotationIncrement, and the decision 270 coefficients times |v|^2, velocities from the frame displacements). The
            // mass-norm difference must be non-zero and within that bound (stiff shape modes make it loose, so no lower
            // bound). (ii) On the moving keyframe itself, every piece's booked drag of the World default equals the
            // independent grad D(x1; x0) . dx of the same pieces (1e-9): the BFD, linear and D_w values are checked where the
            // body really moves.
            let masses = bare.state.inverseMasses.map { 1.0 / $0 }
            let beta = standard.bodies[0].kernel.formDragBeta
            let ring = bare.formDragOuterRing
            let free = masses.map { _ in true }
            let isotropicCoefficients = isotropic.bodies[0].kernel.airDragCoefficients
            var forceNorm = 0.0
            for k in 1..<standardTrajectory.count {
                let x0 = standardTrajectory[k - 1], x = standardTrajectory[k]
                let reference = bfdReference(ring: ring, x0: x0, x: x, beta: beta, lambda: 1.0, kappa: 0.02, vn: 0.003, vt: 0.003, h: frameDt, free: free)
                let increment = rotationIncrement(x0: x0, x: x, masses: masses)
                let c0 = massCenter(x0, masses)
                var squared = 0.0
                for i in x0.indices {
                    let r = x0[i] - c0
                    let rotation = Vec2(x: -r.y, y: r.x) * (masses[i] / increment.inertia) * (0.6 * increment.inertia * increment.q / frameDt)
                    let v = (x[i] - x0[i]) / frameDt
                    let force = (reference.gradient[i] + rotation).length + isotropicCoefficients[i] * v.lengthSquared
                    squared += force * force / masses[i]
                }
                forceNorm = max(forceNorm, sqrt(squared))
            }
            let horizon = 6.0 * frameDt
            let bound = horizon * horizon * forceNorm
            let absolute = sqrt(zip(a, b).enumerated().reduce(0.0) { $0 + masses[$1.offset] * ($1.element.0 - $1.element.1).lengthSquared })
            try expect(absolute <= bound && absolute > 0.0, "\(frame): ||World default - phi_f = 0||_M \(absolute) against the drag response bound T^2 max||F||_M^-1 \(bound)")
            var pieces = try World(bodies: [bare], configuration: WorldConfiguration())
            var worstPiece = 0.0, bookedTotal = 0.0
            for _ in 0..<12 {
                let x0 = pieces.bodies[0].kernel.state.positions
                let result = pieces.step(dt: 0.5 * frameDt, substeps: 1, gravity: .zero)
                try expect(result.stopReason.isSuccess && result.segments.count == 1, "\(frame) pieces: \(result.stopReason)")
                let x1 = pieces.bodies[0].kernel.state.positions
                let h = result.segments[0].h
                let reference = bfdReference(ring: ring, x0: x0, x: x1, beta: beta, lambda: 1.0, kappa: 0.02, vn: 0.003, vt: 0.003, h: h, free: free)
                let increment = rotationIncrement(x0: x0, x: x1, masses: masses)
                var expected = 0.6 * increment.inertia * increment.q * increment.q / h
                for i in x0.indices { expected += Vec2.dot(reference.gradient[i], x1[i] - x0[i]) }
                worstPiece = max(worstPiece, abs(result.segments[0].dragDissipation - expected) / expected)
                bookedTotal += result.segments[0].dragDissipation
            }
            try expect(worstPiece <= 1e-9, "\(frame): booked drag of the moving keyframe against the independent grad D . dx: \(worstPiece)")
            lines.append("\(frame.rawValue):restMotion=\(motion)m relDiff=\(difference) diff/dragBound=\(String(format: "%.3e", absolute / bound)) pieceDrag=\(String(format: "%.3e", bookedTotal))J rel=\(String(format: "%.1e", worstPiece))")
        } else {
            lines.append("\(frame.rawValue):restMotion=\(motion)m relDiff=\(difference)")
        }
    }
    print("BM2 endPointZero=true kernelZero=7/7 bitwisePhi0=true " + lines.joined(separator: " "))
}

private func bounds(_ p: [Vec2]) -> (lower: Vec2, upper: Vec2) {
    (Vec2(x: p.map(\.x).min()!, y: p.map(\.y).min()!), Vec2(x: p.map(\.x).max()!, y: p.map(\.y).max()!))
}

/// Smooth random velocity field: rigid part plus low Fourier modes along the outer ring spread to all particles by the
/// nearest ring vertex, scaled to a boundary RMS of `rms` m/s.
private func smoothVelocities(_ kernel: Kernel, random: inout LCG, rms: Double) -> [Vec2] {
    let x0 = kernel.state.positions
    let ring = kernel.formDragOuterRing
    let c = massCenter(x0, kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 })
    let base = Vec2(x: random.next() - 0.5, y: random.next() - 0.5)
    let spin = random.next() - 0.5
    var modes: [(Int, Vec2, Double)] = []
    for m in 1...4 { modes.append((m, Vec2(x: random.next() - 0.5, y: random.next() - 0.5), 2.0 * Double.pi * random.next())) }
    let raw = x0.indices.map { p -> Vec2 in
        let d = x0[p] - c
        let phase = atan2(d.y, d.x)
        var v = base + Vec2(x: -d.y, y: d.x) * (spin * 20.0)
        for (m, amplitude, offset) in modes { v += amplitude * cos(Double(m) * phase + offset) }
        return v
    }
    let boundaryRMS = sqrt(ring.reduce(0.0) { $0 + raw[$1].lengthSquared } / Double(ring.count))
    return raw.map { $0 * (rms / boundaryRMS) }
}

private func testBM3Dissipation() throws {
    // 2000 random steps (round, notes, bunny; smooth random velocity fields up to 2 m/s, static air): grad D . r = 3 D, every
    // end-point block PSD, the WTD fixture (0.1 m/s translation plus a 2/s contraction) dissipates. segmentLedger on 30 of
    // the steps: drag = grad D(x1; x0) . (x1 - x0) = sum a (w|s_n|^3 + kappa|s_t|^3)/h^2 and material equal to the phi_f = 0
    // World on the same (x0, x1).
    var random = LCG(state: 2026092403)
    var worstIdentity = 0.0, minimumEigen = Double.infinity, minimumDissipation = Double.infinity, worstLedger = 0.0, worstMaterial = 0.0
    var ledgerChecks = 0
    for shape in ["round", "notes", "bunny"] {
        let body = try standardBody(shape, drag: cubicDrag())
        let isotropic = try standardBody(shape, drag: .decision270)
        let kernel = body.kernel
        let world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: nil))
        let world270 = try World(bodies: [isotropic.kernel], configuration: WorldConfiguration(boundaryDrag: nil))
        let x0 = kernel.state.positions
        let free = kernel.state.inverseMasses.map { $0 > 0.0 }
        for trial in 0..<667 {
            let v = smoothVelocities(kernel, random: &random, rms: 0.05 + 1.95 * random.next())
            let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
            let e = kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
            let power = x0.indices.reduce(0.0) { $0 + Vec2.dot(e.gradient[$1], x[$1] - x0[$1]) }
            worstIdentity = max(worstIdentity, abs(power - 3.0 * e.energy) / (3.0 * e.energy))
            minimumDissipation = min(minimumDissipation, power)
            if trial % 25 == 0 {
                let blocks = dragBlocks(kernel, positions: x, substepStart: x0, h: bfdH).blocks
                for (xx, yy, xy) in blocks where xx != 0.0 || yy != 0.0 {
                    let mean = 0.5 * (xx + yy), radius = sqrt(0.25 * (xx - yy) * (xx - yy) + xy * xy)
                    minimumEigen = min(minimumEigen, (mean - radius) / max(mean + radius, 1e-300))
                }
                let reference = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x, beta: kernel.formDragBeta, lambda: 1.0, kappa: 0.02, vn: 0.0, vt: 0.0, h: bfdH, free: free)
                let ledger = world.segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
                let ledger270 = world270.segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
                worstLedger = max(worstLedger, abs(ledger.drag - 3.0 * reference.cubic) / (3.0 * reference.cubic))
                worstMaterial = max(worstMaterial, abs(ledger.material - ledger270.material) / (abs(ledger270.material) + ledger.drag))
                ledgerChecks += 1
            }
        }
        // WTD fixture: translation 0.1 m/s plus a uniform 2/s contraction about the centroid.
        let c = massCenter(x0, body.masses)
        let x = x0.map { $0 + (Vec2(x: 0.1, y: 0.0) - ($0 - c) * 2.0) * bfdH }
        let e = kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
        let fixture = x0.indices.reduce(0.0) { $0 + Vec2.dot(e.gradient[$1], x[$1] - x0[$1]) }
        minimumDissipation = min(minimumDissipation, fixture)
        try expect(fixture > 0.0, "\(shape): the translation-plus-contraction fixture must dissipate: \(fixture)")
    }
    try expect(worstIdentity <= 1e-12 && minimumDissipation > 0.0, "grad D . r = 3 D: \(worstIdentity), minimum dissipation \(minimumDissipation)")
    try expect(minimumEigen >= -1e-12, "end-point blocks must be PSD: \(minimumEigen)")
    try expect(worstLedger <= 1e-12 && worstMaterial <= 1e-9, "ledger drag vs sum a(...)/h^2: \(worstLedger); material vs phi_f = 0: \(worstMaterial)")
    print("BM3 steps=2001 identity=\(worstIdentity) minEigenRel=\(minimumEigen) minDissipation=\(minimumDissipation) ledgerChecks=\(ledgerChecks) ledgerDrag=\(worstLedger) materialVsPhi0=\(worstMaterial)")
}

/// Rigid translation at |V| in direction phi: along-velocity force over C |V|^2 and the lateral one.
private func translationCoefficients(_ body: StandardBody, speed: Double = 1.0, phi: Double, x0: [Vec2]? = nil) -> (along: Double, lateral: Double, torque: Double, force: Vec2) {
    let u = Vec2(x: cos(phi), y: sin(phi))
    let r = bfdResponse(body.kernel, x0: x0 ?? body.kernel.state.positions) { _ in u * speed }
    let scale = body.dragC * speed * speed
    return (-Vec2.dot(r.force, u) / scale, Vec2.dot(r.force, Vec2(x: -u.y, y: u.x)) / scale, r.torque, r.force)
}

/// Design 3.1 table: along-velocity range (over C), lever arm upper bound (m) and 1 m/s angular acceleration bound.
private let bfdTable: [String: (along: (Double, Double), lever: Double, alpha: Double)] = [
    "round": ((0.68, 1.28), 33.6e-3, 2.35), "notes": ((0.68, 1.27), 23.4e-3, 1.19), "donut": ((0.97, 1.02), 20.3e-3, 2.29),
    "heart": ((0.94, 1.05), 4.8e-3, 0.25), "bunny": ((0.53, 1.55), 47.6e-3, 4.94), "treble": ((0.81, 1.15), 12.2e-3, 0.54),
    "rabbit-cookie": ((0.72, 1.30), 26.5e-3, 1.51),
]

private func testBM4TranslationTotal() throws {
    // (a) beta P_ref (4/(3 pi)) ((1 + lambda)/2 + kappa_t) = phi_f C (1e-12, phi_f 1 and 0.5, lambda 1 and 0.4); (b) the
    // along-velocity force averaged over 72 and 360 equally spaced directions against C |V|^2 (1e-6 and 1e-8); (c) the
    // per-direction range within the design 3.1 table +-0.01. (d) KernelTests 59/59 with phi_f = 0 is run separately.
    var lines: [String] = []
    var worstIdentity = 0.0
    for shape in bfdShapes {
        for (share, lambda) in [(1.0, 1.0), (0.5, 0.4)] {
            let body = try standardBody(shape, drag: cubicDrag(lambda: lambda, share: share))
            let k = body.kernel
            let identity = k.formDragBeta * k.formDragReferencePerimeter * (4.0 / (3.0 * Double.pi)) * (0.5 * (1.0 + lambda) + 0.02) / (share * body.dragC) - 1.0
            worstIdentity = max(worstIdentity, abs(identity))
        }
        let body = try standardBody(shape, drag: cubicDrag())
        let rows360 = (0..<360).map { translationCoefficients(body, phi: Double($0) * 2.0 * Double.pi / 360.0).along }
        let rows72 = (0..<72).map { translationCoefficients(body, phi: Double($0) * 2.0 * Double.pi / 72.0).along }
        let average72 = rows72.reduce(0.0, +) / 72.0 - 1.0, average360 = rows360.reduce(0.0, +) / 360.0 - 1.0
        let range = (rows360.min()!, rows360.max()!)
        let table = bfdTable[shape]!
        try expect(abs(average72) <= 1e-6 && abs(average360) <= 1e-8, "\(shape): direction averages 72 \(average72), 360 \(average360)")
        try expect(abs(range.0 - table.along.0) <= 0.01 && abs(range.1 - table.along.1) <= 0.01, "\(shape): along range \(range) vs design \(table.along)")
        lines.append("\(shape):avg72=\(average72),avg360=\(average360),along=\(String(format: "%.3f", range.0))-\(String(format: "%.3f", range.1))")
    }
    try expect(worstIdentity <= 1e-12, "identity: \(worstIdentity)")
    print("BM4 identity=\(worstIdentity) " + lines.joined(separator: " "))
}

private func testBM5Invariance() throws {
    // The same relative displacement at a shifted configuration (x0 + b, x + b) gives the same gradient (1e-12); r = 0
    // gives 0. The air-flow part (object and flow at the same speed, both shifted by 0.4 m/s) enters with D-3 (batch 4).
    var random = LCG(state: 2026092405)
    var worst = 0.0
    for shape in ["round", "notes", "donut"] {
        let body = try standardBody(shape)
        let x0 = body.kernel.state.positions
        let v = smoothVelocities(body.kernel, random: &random, rms: 1.0)
        let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
        let shift = Vec2(x: 0.4, y: -0.25)
        let a = body.kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
        let b = body.kernel.formDragEvaluation(positions: x.map { $0 + shift }, substepStart: x0.map { $0 + shift }, h: bfdH)
        let scale = a.gradient.reduce(0.0) { max($0, $1.length) }
        worst = max(worst, zip(a.gradient, b.gradient).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / scale, abs(a.energy - b.energy) / a.energy)
    }
    try expect(worst <= 1e-12, "shifted configuration: \(worst)")
    print("BM5 shiftInvariance=\(worst) airflow=batch4")
}

/// Normal modes on the outer ring: velocity n_k cos(m s_k 2 pi / P + offset) at every outer vertex (0 elsewhere).
private func ringMode(_ kernel: Kernel, m: Int, offset: Double) -> [Vec2] {
    let x0 = kernel.state.positions
    let ring = kernel.formDragOuterRing
    var normals = Array(repeating: Vec2.zero, count: x0.count)
    kernel.forEachFormDragEndPoint(substepStart: x0) { vertex, normal, _ in normals[vertex] += normal }
    var arc = [0.0]
    for k in 1..<ring.count { arc.append(arc[k - 1] + (x0[ring[k]] - x0[ring[k - 1]]).length) }
    let perimeter = arc.last! + (x0[ring[0]] - x0[ring.last!]).length
    var field = Array(repeating: Vec2.zero, count: x0.count)
    for (k, p) in ring.enumerated() { field[p] = normals[p] / normals[p].length * cos(2.0 * Double.pi * Double(m) * arc[k] / perimeter + offset) }
    let rms = sqrt(ring.reduce(0.0) { $0 + field[$1].lengthSquared } / Double(ring.count))
    return field.map { $0 / rms }
}

private func testBM6OddNoRectification() throws {
    // lambda = 1: F(-V) = -F(V) bitwise for rigid translation; over one period of each of six ring modes (m = 1 to 6,
    // boundary RMS 1 m/s, 48 samples) the average net force and torque are below 1e-12 C (torque with C times the
    // width); control: lambda = 0 rectifies (bunny >= 0.05 C, round and notes >= 0.01 C at the most rectifying mode).
    var lines: [String] = []
    for shape in ["round", "notes", "bunny"] {
        var worstOne = 0.0
        var bestZero = 0.0
        for lambda in [1.0, 0.0] {
            let body = try standardBody(shape, drag: cubicDrag(lambda: lambda))
            let x0 = body.kernel.state.positions
            let width = bounds(x0).upper.x - bounds(x0).lower.x
            if lambda == 1.0 {
                // Bitwise at the end point (r and -r exact); on the ring x0 +- V h rounds, so 1e-12 relative.
                var random = LCG(state: 2026092406)
                for _ in 0..<50 {
                    let angle = 2.0 * Double.pi * random.next()
                    let n = Vec2(x: cos(angle), y: sin(angle))
                    let r = Vec2(x: random.next() - 0.5, y: random.next() - 0.5) * 0.01
                    let a = BoundaryFormDrag.evaluate(relative: r, normal: n, weight: 1e-3, lambda: 1.0, kappa: 0.02, viscousNormal: 0.003, viscousTangential: 0.003, h: bfdH)
                    let b = BoundaryFormDrag.evaluate(relative: r * -1.0, normal: n, weight: 1e-3, lambda: 1.0, kappa: 0.02, viscousNormal: 0.003, viscousTangential: 0.003, h: bfdH)
                    try expect(a.gradient == b.gradient * -1.0, "F(-r) must be -F(r) bitwise at an end point")
                }
                for phi in stride(from: 0.0, to: 2.0 * Double.pi, by: 0.37) {
                    let u = Vec2(x: cos(phi), y: sin(phi))
                    let forward = bfdResponse(body.kernel, x0: x0) { _ in u }, backward = bfdResponse(body.kernel, x0: x0) { _ in u * -1.0 }
                    let scale = forward.gradient.reduce(0.0) { max($0, $1.length) }
                    try expect(forward.gradient.indices.allSatisfy { (forward.gradient[$0] + backward.gradient[$0]).length <= 1e-12 * scale }, "\(shape): F(-V) must be -F(V)")
                }
            }
            for m in 1...6 {
                let mode = ringMode(body.kernel, m: m, offset: 0.3 * Double(m))
                var force = Vec2.zero, torque = 0.0
                let samples = 48
                for s in 0..<samples {
                    let phase = sin(2.0 * Double.pi * (Double(s) + 0.5) / Double(samples))
                    let r = bfdResponse(body.kernel, x0: x0) { mode[$0] * phase }
                    force += r.force / Double(samples)
                    torque += r.torque / Double(samples)
                }
                let size = max(force.length / body.dragC, abs(torque) / (body.dragC * width))
                if lambda == 1.0 { worstOne = max(worstOne, size) } else { bestZero = max(bestZero, size) }
            }
        }
        try expect(worstOne <= 1e-12, "\(shape): lambda = 1 mode average \(worstOne) C")
        try expect(bestZero >= (shape == "bunny" ? 0.05 : 0.01), "\(shape): the lambda = 0 control must rectify: \(bestZero) C")
        lines.append("\(shape):lambda1=\(worstOne)C,lambda0=\(bestZero)C")
    }
    print("BM6 oddBitwise=true " + lines.joined(separator: " "))
}

private func testBM7Holes() throws {
    // Hole-ring end points get no gradient and no K0 block (donut, treble); the donut along-velocity force stays within
    // 0.95 C to 1.05 C over 72 directions.
    var lines: [String] = []
    var random = LCG(state: 2026092407)
    for shape in ["donut", "treble"] {
        let body = try standardBody(shape, drag: cubicDrag())
        let holes = Set(body.kernel.reference.rings.filter { $0.role == .hole }.flatMap(\.indices))
        try expect(!holes.isEmpty, "\(shape) must have a hole")
        let x0 = body.kernel.state.positions
        let v = x0.indices.map { _ in Vec2(x: random.next() - 0.5, y: random.next() - 0.5) * 2.0 }
        let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
        let e = body.kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
        let blocks = dragBlocks(body.kernel, positions: x, substepStart: x0, h: bfdH).blocks
        try expect(holes.allSatisfy { e.gradient[$0] == .zero && blocks[$0].0 == 0.0 && blocks[$0].1 == 0.0 && blocks[$0].2 == 0.0 }, "\(shape): hole end points must be 0")
        var range = (Double.infinity, -Double.infinity)
        if shape == "donut" {
            for k in 0..<72 {
                let along = translationCoefficients(body, phi: Double(k) * 2.0 * Double.pi / 72.0).along
                range = (min(range.0, along), max(range.1, along))
            }
            try expect(range.0 >= 0.95 && range.1 <= 1.05, "donut along range \(range)")
            lines.append("donut:along=\(range.0)-\(range.1)")
        }
        lines.append("\(shape):holeVertices=\(holes.count)")
    }
    print("BM7 " + lines.joined(separator: " "))
}

private func testBM8Structure() throws {
    // The K0 pattern, its cache key and the Schur rows of the World default equal those of phi_f = 0 (the drag coupling slot
    // stays on; D_w adds no row at k_w h = 2.5e-3); the implicit speed of one free end point moving face-on equals
    // 2 v0/(1 + sqrt(1 + 4 a h v0/m)) (1e-12).
    for shape in ["round", "notes", "donut"] {
        let bare = try standardBody(shape, drag: nil).kernel
        let standard = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: .standard))
        let isotropic = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: .decision270))
        let a = standard.makeLayout(bodyIndices: [0]), b = isotropic.makeLayout(bodyIndices: [0])
        try expect(a.includeDragCoupling && b.includeDragCoupling && a.rowDOFs == b.rowDOFs && a.dofCount == b.dofCount, "\(shape): layout and drag coupling must be unchanged")
        let pa = Kernel.makeGlobalSparsePattern(rowDOFs: a.rowDOFs, dofCount: a.dofCount, includeDragCoupling: a.includeDragCoupling)!
        let pb = Kernel.makeGlobalSparsePattern(rowDOFs: b.rowDOFs, dofCount: b.dofCount, includeDragCoupling: b.includeDragCoupling)!
        defer {
            if let s = pa.symbolicFactorization { SparseCleanup(s) }
            if let s = pb.symbolicFactorization { SparseCleanup(s) }
        }
        try expect(patternArrays(pa) == patternArrays(pb), "\(shape): K0 pattern must be unchanged")
        let x0 = bare.state.positions
        let x = x0.map { $0 + Vec2(x: 1.0, y: 0.3) * bfdH }
        let positions = standard.islandPositions(layout: a, bodyPositions: [x])
        let sa = standard.assemble(layout: a, positions: positions, substepStart: [x0], inertialTarget: [x0], h: bfdH).system
        let sb = isotropic.assemble(layout: b, positions: positions, substepStart: [x0], inertialTarget: [x0], h: bfdH).system
        try expect(sa.lowRankRows.count == sb.lowRankRows.count && sa.rows.count == sb.rows.count, "\(shape): no new Schur row: \(sa.lowRankRows.count) vs \(sb.lowRankRows.count)")
    }
    var worst = 0.0
    for (a, m, v0) in [(2e-4, 1e-4, 1.0), (1e-3, 3e-5, 3.0), (5e-5, 2e-3, 0.3)] {
        let h = bfdH
        let n = Vec2(x: 0.0, y: 1.0)
        let analytic = 2.0 * v0 / (1.0 + sqrt(1.0 + 4.0 * a * h * v0 / m))
        let x = n * (analytic * h)
        let drag = BoundaryFormDrag.evaluate(relative: x, normal: n, weight: a, lambda: 1.0, kappa: 0.02, viscousNormal: 0.0, viscousTangential: 0.0, h: h)
        let residual = m / (h * h) * (x.y - v0 * h) + drag.gradient.y
        worst = max(worst, abs(residual) / (m / h * v0))
    }
    try expect(worst <= 1e-12, "single end point implicit speed: \(worst)")
    print("BM8 patternUnchanged=true cacheKeyUnchanged=true noNewRow=true endPointImplicit=\(worst)")
}

/// Zero-torque directions of rigid translation at 1 m/s: velocity angle, stability (d tau / d phi > 0).
private func zeroTorqueDirections(_ body: StandardBody) -> [(angle: Double, stable: Bool)] {
    func tau(_ phi: Double) -> Double { translationCoefficients(body, phi: phi).torque }
    var result: [(Double, Bool)] = []
    let n = 720
    for k in 0..<n {
        var a = Double(k) * 2.0 * Double.pi / Double(n), b = Double(k + 1) * 2.0 * Double.pi / Double(n)
        var ta = tau(a)
        let tb = tau(b)
        if ta == 0.0 || ta * tb > 0.0 { continue }
        for _ in 0..<50 {
            let mid = 0.5 * (a + b), tm = tau(mid)
            if (tm > 0.0) == (ta > 0.0) { a = mid; ta = tm } else { b = mid }
        }
        let phi = 0.5 * (a + b)
        result.append((phi * 180.0 / Double.pi, tau(phi + 1e-5) - tau(phi - 1e-5) > 0.0))
    }
    return result
}

private func testBM9TranslationTorque() throws {
    // Seven assets x 72 directions: lever arm and 1 m/s angular acceleration upper bounds within 5 % of the design 3.1 table;
    // zero-torque stability as in design 3.2 (round stable near 89 deg and unstable near 269 deg, notes stable near 82 deg,
    // bunny stable near 270 deg); the decision 270 drag has no torque (c_i / m_i uniform).
    var lines: [String] = []
    for shape in bfdShapes {
        let body = try standardBody(shape, drag: cubicDrag())
        let x0 = body.kernel.state.positions
        let masses = body.masses
        let c = massCenter(x0, masses)
        let inertia = zip(x0, masses).reduce(0.0) { $0 + $1.1 * ($1.0 - c).lengthSquared }
        var lever = 0.0, alpha = 0.0
        for k in 0..<72 {
            let row = translationCoefficients(body, phi: Double(k) * 2.0 * Double.pi / 72.0)
            lever = max(lever, abs(row.torque) / row.force.length)
            alpha = max(alpha, abs(row.torque) / inertia)
        }
        let table = bfdTable[shape]!
        try expect(abs(lever / table.lever - 1.0) <= 0.05 && abs(alpha / table.alpha - 1.0) <= 0.05, "\(shape): lever \(lever) alpha \(alpha) vs \(table.lever) \(table.alpha)")
        let isotropic = try standardBody(shape, drag: .decision270)
        var torque270 = 0.0, force270 = 0.0
        for i in x0.indices {
            let f = QuadraticAirDrag.evaluate(displacement: Vec2(x: 0.6, y: 0.8) * bfdH, coefficient: isotropic.kernel.airDragCoefficients[i], h: bfdH).gradient
            torque270 += Vec2.cross(x0[i] - c, f)
            force270 += f.length
        }
        try expect(abs(torque270) <= 1e-12 * force270 * lever, "\(shape): decision 270 torque \(torque270)")
        var stability = ""
        if ["round", "notes", "bunny"].contains(shape) {
            let zeros = zeroTorqueDirections(body)
            func has(_ angle: Double, _ stable: Bool) -> Bool { zeros.contains { abs($0.angle - angle) <= 3.0 && $0.stable == stable } }
            let expected: [(Double, Bool)] = shape == "round" ? [(89.4, true), (269.4, false)] : (shape == "notes" ? [(81.8, true)] : [(269.9, true), (89.9, false)])
            try expect(expected.allSatisfy { has($0.0, $0.1) }, "\(shape): zero-torque directions \(zeros) vs \(expected)")
            stability = ",zeros=" + zeros.map { "\(String(format: "%.2f", $0.angle))\($0.stable ? "s" : "u")" }.joined(separator: "/")
        }
        lines.append("\(shape):lever=\(String(format: "%.2f", 1e3 * lever))mm,alpha=\(String(format: "%.3f", alpha))\(stability)")
    }
    print("BM9 " + lines.joined(separator: " "))
}

private func testBM11WindwardSemantics() throws {
    // lambda = 0, one edge: an end point moving along +n gets -a |v_n| v_n n, along -n no normal force. Every asset ring:
    // sum_e L_e n_e . (mid_e - p) = 2 A (divergence theorem, Kernel normals), and the Kernel lambda = 0 BFD of rigid
    // translation equals the independent windward-only sum.
    let n = Vec2(x: 0.28, y: 0.96), a = 7e-4, h = bfdH
    for speed in [0.5, 2.0] {
        let forward = BoundaryFormDrag.evaluate(relative: n * (speed * h), normal: n, weight: a, lambda: 0.0, kappa: 0.02, viscousNormal: 0.0, viscousTangential: 0.0, h: h)
        let expected = n * (a * speed * speed)
        try expect((forward.gradient - expected).length <= 1e-12 * expected.length, "windward end point: \(forward.gradient) vs \(expected)")
        let backward = BoundaryFormDrag.evaluate(relative: n * (-speed * h), normal: n, weight: a, lambda: 0.0, kappa: 0.02, viscousNormal: 0.0, viscousTangential: 0.0, h: h)
        try expect(Vec2.dot(backward.gradient, n) == 0.0, "leeward end point: normal force must be 0: \(backward.gradient)")
    }
    var worstArea = 0.0, worstSum = 0.0
    for shape in bfdShapes {
        let body = try standardBody(shape, drag: cubicDrag(lambda: 0.0))
        let kernel = body.kernel
        let x0 = kernel.state.positions
        let ring = kernel.formDragOuterRing
        var edgeNormals: [Int: Vec2] = [:]
        var visit = 0
        kernel.forEachFormDragEndPoint(substepStart: x0) { vertex, normal, _ in
            if visit % 2 == 0 { edgeNormals[vertex] = normal }
            visit += 1
        }
        var area = 0.0, flux = 0.0
        for k in ring.indices { area += 0.5 * Vec2.cross(x0[ring[k]], x0[ring[(k + 1) % ring.count]]) }
        let p = x0[ring[0]] + Vec2(x: 0.013, y: -0.021)
        for k in ring.indices {
            let i = ring[k], j = ring[(k + 1) % ring.count]
            guard let normal = edgeNormals[i] else { continue }
            flux += (x0[j] - x0[i]).length * Vec2.dot(normal, (x0[i] + x0[j]) * 0.5 - p)
        }
        worstArea = max(worstArea, abs(flux - 2.0 * abs(area)) / (2.0 * abs(area)))
        let free = kernel.state.inverseMasses.map { $0 > 0.0 }
        for phi in [0.3, 1.9, 4.1] {
            let x = x0.map { $0 + Vec2(x: cos(phi), y: sin(phi)) * h }
            let reference = bfdReference(ring: ring, x0: x0, x: x, beta: kernel.formDragBeta, lambda: 0.0, kappa: 0.02, vn: 0.0, vt: 0.0, h: h, free: free)
            let e = kernel.formDragEvaluation(positions: x, substepStart: x0, h: h)
            let scale = reference.gradient.reduce(0.0) { max($0, $1.length) }
            worstSum = max(worstSum, zip(e.gradient, reference.gradient).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / scale)
        }
    }
    try expect(worstArea <= 1e-12, "outward normals: divergence identity \(worstArea)")
    try expect(worstSum <= 1e-12, "lambda = 0 windward-only sum: \(worstSum)")
    print("BM11 endPoint=true divergence=\(worstArea) windwardSum=\(worstSum)")
}

private func testBM12DeflatedMaxFold() throws {
    // Deflated and max keyframes: per-direction along force <= 1.1 x (perimeter ratio x table upper bound) and <= beta P
    // |V|^2; an artificial fold (an arc of the deflated ring mirrored across its chord, plus one edge shorter than 1e-12 m)
    // stays finite with the degenerate edge contributing exactly 0; the drag block over the inertia m/h^2 is registered.
    // Review M4/E8: the Kernel's along force of every keyframe and direction must equal (1e-12) the independent geometric
    // value (beta / C) sum_e L_e (|n.d|^3 + kappa_t |t.d|^3) of the raw asset keyframe's outer ring; donut deflated exceeds
    // 1.1 through that geometry alone (its deflated outer ring is more directional than the normal one), so its exception
    // is tied to the recomputed geometric value of the asset, not to a round limit.
    var lines: [String] = []
    var tableBound = 0.0
    var overTable: [String] = []
    var worstGeometry = 0.0
    var geometricOver: [String: Double] = [:]
    for shape in bfdShapes {
        var parts: [String] = []
        for frame in [AssetFrame.deflated, .max] {
            let body = try standardBody(shape, frame: frame, drag: cubicDrag())
            let x0 = body.kernel.state.positions
            let ring = body.kernel.formDragOuterRing
            let perimeter = ring.indices.reduce(0.0) { $0 + (x0[ring[($1 + 1) % ring.count]] - x0[ring[$1]]).length }
            let ratio = perimeter / body.kernel.formDragReferencePerimeter
            let raw = body.asset.positions(for: frame)
            let rawRing = body.asset.rings[0].indices
            try expect(rawRing == ring, "\(shape): the Kernel's outer ring must be the asset's outer loop")
            func geometric(_ phi: Double) -> Double {
                let d = Vec2(x: cos(phi), y: sin(phi))
                var sum = 0.0
                for k in rawRing.indices {
                    let e = raw[rawRing[(k + 1) % rawRing.count]] - raw[rawRing[k]]
                    let length = e.length
                    if length < 1e-12 { continue }
                    let c = Vec2.cross(e, d) / length, t = Vec2.dot(e, d) / length
                    sum += length * (pow(abs(c), 3) + 0.02 * pow(abs(t), 3))
                }
                return body.kernel.formDragBeta / body.dragC * sum
            }
            var worst = 0.0, analytic = 0.0, geometryWorst = 0.0
            for k in 0..<72 {
                let phi = Double(k) * 2.0 * Double.pi / 72.0
                let row = translationCoefficients(body, phi: phi)
                let expected = geometric(phi)
                worstGeometry = max(worstGeometry, abs(row.along - expected) / expected)
                worst = max(worst, row.along / (ratio * bfdTable[shape]!.along.1))
                geometryWorst = max(geometryWorst, expected / (ratio * bfdTable[shape]!.along.1))
                analytic = max(analytic, row.force.length / (body.kernel.formDragBeta * perimeter))
            }
            try expect(analytic <= 1.0 + 1e-12, "\(shape) \(frame): analytic bound \(analytic)")
            tableBound = max(tableBound, worst)
            if worst > 1.1 { overTable.append("\(shape)-\(frame.rawValue)") }
            if geometryWorst > 1.1 { geometricOver["\(shape)-\(frame.rawValue)"] = geometryWorst }
            let masses = body.masses
            let blocks = dragBlocks(body.kernel, positions: x0.map { $0 + Vec2(x: 0.7, y: 0.7) * bfdH }, substepStart: x0, h: bfdH).blocks
            let ratios = ring.map { max(blocks[$0].0, blocks[$0].1) / (masses[$0] / (bfdH * bfdH)) }.sorted()
            let alongs = (0..<72).map { translationCoefficients(body, phi: Double($0) * 2.0 * Double.pi / 72.0).along }
            parts.append("\(frame.rawValue)[along=\(String(format: "%.3f", alongs.min()!))-\(String(format: "%.3f", alongs.max()!))C,P/Pref=\(String(format: "%.3f", ratio)),along/bound=\(String(format: "%.3f", worst)),hessInertiaMax=\(String(format: "%.2e", ratios.last!)),median=\(String(format: "%.2e", ratios[ratios.count / 2]))]")
        }
        lines.append("\(shape):" + parts.joined(separator: ","))
    }
    // Artificial fold of the round deflated ring.
    let body = try standardBody("round", frame: .deflated, drag: cubicDrag())
    var x0 = body.kernel.state.positions
    let ring = body.kernel.formDragOuterRing
    let first = ring[10], last = ring[30]
    let chord = x0[last] - x0[first]
    let axis = chord / chord.length
    for k in 11..<30 {
        let d = x0[ring[k]] - x0[first]
        let along = Vec2.dot(d, axis)
        x0[ring[k]] = x0[first] + axis * along - (d - axis * along)
    }
    x0[ring[40]] = x0[ring[41]] + Vec2(x: 1e-13, y: 0.0)
    var foldWorst = 0.0
    var finite = true
    for k in 0..<72 {
        let phi = Double(k) * 2.0 * Double.pi / 72.0
        let r = bfdResponse(body.kernel, x0: x0) { _ in Vec2(x: cos(phi), y: sin(phi)) }
        finite = finite && r.force.x.isFinite && r.force.y.isFinite && r.gradient.allSatisfy { $0.x.isFinite && $0.y.isFinite }
        let perimeter = ring.indices.reduce(0.0) { $0 + (x0[ring[($1 + 1) % ring.count]] - x0[ring[$1]]).length }
        foldWorst = max(foldWorst, r.force.length / (body.kernel.formDragBeta * perimeter))
    }
    var degenerate = 0
    body.kernel.forEachFormDragEndPoint(substepStart: x0) { vertex, _, _ in if vertex == ring[40] || vertex == ring[41] { degenerate += 1 } }
    try expect(finite && foldWorst <= 1.0 + 1e-12 && degenerate == 2, "fold: finite \(finite), bound \(foldWorst), end points on the degenerate edge's vertices \(degenerate) (only the two neighbouring edges)")
    try expect(worstGeometry <= 1e-12, "along force against the independent raw-keyframe geometry: \(worstGeometry)")
    // Known deviation (README): donut deflated reads 1.128 against the design's fold_chk maximum 1.016. The raw keyframe
    // geometry alone gives 1.128 (the Kernel equals it to 1e-12 above), so the exception holds only while the asset's
    // geometric value stays there (+-1e-3); every other keyframe keeps 1.1.
    let donutGeometry = geometricOver["donut-deflated"] ?? 0.0
    overTable.removeAll { $0 == "donut-deflated" && abs(donutGeometry - 1.128) <= 1e-3 }
    try expect(overTable.isEmpty && Set(geometricOver.keys).isSubset(of: ["donut-deflated"]), "keyframes above 1.1 x (perimeter ratio x table bound): \(overTable) (max \(tableBound), geometric \(geometricOver)); " + lines.joined(separator: " "))
    print("BM12 " + lines.joined(separator: " ") + " geometryRel=\(worstGeometry) donutDeflatedGeometric=\(String(format: "%.4f", donutGeometry)) fold:bound=\(foldWorst),finite=\(finite),degenerateSkipped=true")
}

private func testBM13LinearDerivatives() throws {
    // Linear low-speed term: (a) energy, gradient and full Hessian against central differences, (b) D_lin h/a and
    // grad D_lin h/a closed forms (1e-12) at two h, (c) at r = 0 the Hessian is (a/h)(v_n n n^T + v_t t t^T).
    var random = LCG(state: 2026092413)
    var worstFD = 0.0, worstClosed = 0.0, worstRest = 0.0
    for lambda in [0.0, 1.0] {
        for (vn, vt) in [(0.0, 0.0), (0.003, 0.003), (0.02, 0.2), (0.2, 0.02)] {
            for h in [1.0 / 240.0, 1.0 / 480.0] {
                for _ in 0..<10 {
                    let angle = 2.0 * Double.pi * random.next()
                    let n = Vec2(x: cos(angle), y: sin(angle)), t = Vec2(x: -sin(angle), y: cos(angle))
                    let a = 1e-3 * (0.5 + random.next())
                    func component() -> Double { let s = (0.2 + 2.8 * random.next()) * h; return random.next() < 0.5 ? -s : s }
                    let r = n * component() + t * component()
                    func full(_ p: Vec2) -> QuadraticAirDragEvaluation { BoundaryFormDrag.evaluate(relative: p, normal: n, weight: a, lambda: lambda, kappa: 0.02, viscousNormal: vn, viscousTangential: vt, h: h) }
                    func cubic(_ p: Vec2) -> QuadraticAirDragEvaluation { BoundaryFormDrag.evaluate(relative: p, normal: n, weight: a, lambda: lambda, kappa: 0.02, viscousNormal: 0.0, viscousTangential: 0.0, h: h) }
                    let e = full(r)
                    let step = 1e-5 * r.length
                    let ex = Vec2(x: step, y: 0.0), ey = Vec2(x: 0.0, y: step)
                    let fd = Vec2(x: (full(r + ex).energy - full(r - ex).energy) / (2.0 * step), y: (full(r + ey).energy - full(r - ey).energy) / (2.0 * step))
                    let cx = (full(r + ex).gradient - full(r - ex).gradient) / (2.0 * step), cy = (full(r + ey).gradient - full(r - ey).gradient) / (2.0 * step)
                    let scale = abs(e.hxx) + abs(e.hyy) + abs(e.hxy)
                    worstFD = max(worstFD, (fd - e.gradient).length / e.gradient.length, max(abs(cx.x - e.hxx), abs(cy.y - e.hyy), abs(cx.y - e.hxy), abs(cy.x - e.hxy)) / scale)
                    if vn + vt > 0.0 {
                        let c = cubic(r)
                        let sn = Vec2.dot(n, r), st = Vec2.dot(t, r)
                        let closedEnergy = (vn * sn * sn + vt * st * st) / 2.0
                        let closedGradient = n * (vn * sn) + t * (vt * st)
                        worstClosed = max(worstClosed, abs((e.energy - c.energy) * h / a - closedEnergy) / closedEnergy, ((e.gradient - c.gradient) * (h / a) - closedGradient).length / closedGradient.length)
                        let rest = full(.zero)
                        let hxx = a / h * (vn * n.x * n.x + vt * t.x * t.x), hxy = a / h * (vn * n.x * n.y + vt * t.x * t.y), hyy = a / h * (vn * n.y * n.y + vt * t.y * t.y)
                        worstRest = max(worstRest, max(abs(rest.hxx - hxx), abs(rest.hxy - hxy), abs(rest.hyy - hyy)) / (a / h * (vn + vt)))
                        try expect(rest.energy == 0.0 && rest.gradient == .zero, "r = 0: energy and gradient must be 0")
                    }
                }
            }
        }
    }
    try expect(worstFD <= 1e-6 && worstClosed <= 1e-9 && worstRest <= 1e-12, "linear term: FD \(worstFD), closed \(worstClosed), rest Hessian \(worstRest)")
    print("BM13 fd=\(worstFD) closed=\(worstClosed) restHessian=\(worstRest)")
}

/// Rigid-rotation drag q = sum g_i . (x_i - x0_i) computed independently (addendum A.1.1).
private func rotationIncrement(x0: [Vec2], x: [Vec2], masses: [Double]) -> (q: Double, inertia: Double) {
    let c = massCenter(x0, masses)
    let inertia = zip(x0, masses).reduce(0.0) { $0 + ($1.1 > 0.0 ? $1.1 * ($1.0 - c).lengthSquared : 0.0) }
    var q = 0.0
    for i in x0.indices where masses[i] > 0.0 {
        let r = x0[i] - c
        q += masses[i] * Vec2.dot(Vec2(x: -r.y, y: r.x), x[i] - x0[i]) / inertia
    }
    return (q, inertia)
}

private func testBM14LowSpeedLedger() throws {
    // Default low-speed terms: grad D_lin . r = 2 D_lin, and the whole drag row of segmentLedger equals
    // sum a (w|s_n|^3 + kappa|s_t|^3)/h^2 + sum a (v_n s_n^2 + v_t s_t^2)/h + phi_f k_w I0 q^2/h (1e-12); material equal to
    // the World without low-speed terms on the same (x0, x1); every step dissipates; the stepped G8 sequence closes under
    // the World default (review E5, below).
    var random = LCG(state: 2026092414)
    var worstLinear = 0.0, worstRow = 0.0, worstMaterial = 0.0, minimum = Double.infinity
    for shape in ["round", "notes", "bunny"] {
        let full = try standardBody(shape, drag: .standard)
        let cubic = try standardBody(shape, drag: cubicDrag())
        let kernel = full.kernel
        let world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: nil))
        let world0 = try World(bodies: [cubic.kernel], configuration: WorldConfiguration(boundaryDrag: nil))
        let x0 = kernel.state.positions
        let free = kernel.state.inverseMasses.map { $0 > 0.0 }
        for trial in 0..<60 {
            let v = smoothVelocities(kernel, random: &random, rms: trial % 3 == 0 ? 0.02 : 1.0)
            let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
            let reference = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x, beta: kernel.formDragBeta, lambda: 1.0, kappa: 0.02, vn: 0.003, vt: 0.003, h: bfdH, free: free)
            let linearEnergy = reference.energy - reference.cubic
            let lin = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x, beta: kernel.formDragBeta, lambda: 1.0, kappa: 0.0, vn: 0.003, vt: 0.003, h: bfdH, free: free)
            let cub = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x, beta: kernel.formDragBeta, lambda: 1.0, kappa: 0.0, vn: 0.0, vt: 0.0, h: bfdH, free: free)
            let linearPower = x0.indices.reduce(0.0) { $0 + Vec2.dot(lin.gradient[$1] - cub.gradient[$1], x[$1] - x0[$1]) }
            worstLinear = max(worstLinear, abs(linearPower - 2.0 * (lin.energy - lin.cubic)) / (2.0 * (lin.energy - lin.cubic)))
            let rotation = rotationIncrement(x0: x0, x: x, masses: full.masses)
            let expected = 3.0 * reference.cubic + 2.0 * linearEnergy + 0.6 * rotation.inertia * rotation.q * rotation.q / bfdH
            let ledger = world.segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
            let ledger0 = world0.segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
            worstRow = max(worstRow, abs(ledger.drag - expected) / expected)
            worstMaterial = max(worstMaterial, abs(ledger.material - ledger0.material) / (abs(ledger0.material) + ledger.drag))
            minimum = min(minimum, ledger.drag)
        }
    }
    try expect(worstLinear <= 1e-12 && worstRow <= 1e-12 && worstMaterial <= 1e-9 && minimum > 0.0, "linear 2D \(worstLinear), drag row \(worstRow), material \(worstMaterial), minimum \(minimum)")
    // Review E5: the G8 (ii) hand event sequence (grab, target moves, move, pin and unpin, releases, regrab) on the soft
    // disc with air drag under the World default (BFD, linear terms and D_w), with both settings allowed and with both
    // locked (orientation hold on): the stepped ledger residual converges at first order (8 and 16 substeps per frame,
    // the G8 (ii) criteria) and does not close without the hand work, end to end.
    var closure: [String] = []
    for (label, rotation) in [("allowed", HandRotationSettings.allowed), ("locked", lockedRotation)] {
        func run(substeps: Int) throws -> (residual: Double, input: Double, scale: Double, balance: Double, drag: Double) {
            var events = try World(bodies: [try handDisc(airDrag: 1e-2)], configuration: WorldConfiguration(handRotation: rotation))
            var grabTarget = Vec2.zero, moveTarget = Vec2.zero
            var drag = 0.0
            let result = try handLedgerRun(&events, frames: 16, substeps: substeps, command: { world, frame in
                let kernel = world.bodies[0].kernel
                switch frame {
                case 2:
                    var grab = handGrabAt(kernel, vertex: 0)
                    grab.target += Vec2(x: 1e-3, y: 0.0)
                    grabTarget = grab.target
                    world.beginHand(.grab, grab, body: 0)
                case 3, 4, 5, 11:
                    grabTarget += Vec2(x: 1e-3, y: 5e-4)
                    world.moveHand(.grab, to: grabTarget, body: 0)
                case 6:
                    let move = HandAnchor.move(kernel: kernel, gravity: gStandard)
                    moveTarget = move.target
                    world.beginHand(.move, move, body: 0)
                case 7, 8, 13:
                    moveTarget += Vec2(x: 0.0, y: 1e-3)
                    world.moveHand(.move, to: moveTarget, body: 0)
                case 9: world.setPinned(true, body: 0)
                case 10: world.setPinned(false, body: 0)
                case 12: world.endHand(.grab, body: 0)
                case 14:
                    world.endHand(.move, body: 0)
                    var grab = handGrabAt(kernel, vertex: 12)
                    grab.target += Vec2(x: -1e-3, y: 0.0)
                    world.beginHand(.grab, grab, body: 0)
                default: break
                }
            }, check: { segment in
                try expect(segment.handDissipation >= 0.0, "hand dissipation must be >= 0: \(segment.handDissipation)")
                drag += segment.dragDissipation
            })
            return (result.residual, result.input, result.scale, result.balance, drag)
        }
        let coarse = try run(substeps: 8), fine = try run(substeps: 16)
        let ratio = coarse.residual / fine.residual
        let extrapolated = 2.0 * fine.residual - coarse.residual
        // The G8 (ii) criteria: first order (1.8 to 2.2), the extrapolated residual within 1 % of |input|, and no closure
        // without the hand work.
        try expect(ratio >= 1.8 && ratio <= 2.2 && abs(extrapolated) <= 0.01 * fine.scale && abs(fine.balance) >= 10.0 * abs(fine.residual) && fine.drag > 0.0,
                   "\(label): stepped ledger under the World default: residual \(coarse.residual) \(fine.residual) ratio \(ratio), extrapolated \(extrapolated) of |input| \(fine.scale), balance without input \(fine.balance), drag \(fine.drag)")
        closure.append("\(label)(residual8=\(String(format: "%.3e", coarse.residual)),residual16=\(String(format: "%.3e", fine.residual)),ratio=\(String(format: "%.3f", ratio)),extrapolated=\(String(format: "%.2e", extrapolated)),input16=\(String(format: "%.3e", fine.scale)),drag16=\(String(format: "%.3e", fine.drag))J)")
    }
    print("BM14 linearIdentity=\(worstLinear) dragRow=\(worstRow) materialVsNoLowSpeed=\(worstMaterial) minimumDrag=\(minimum) steppedDefault:" + closure.joined(separator: ","))
}

/// A.1.2 table: k_n and k_t (normal, deflated).
private let bfdRotationTable: [String: (kn: (Double, Double), kt: (Double, Double))] = [
    "round": ((0.652, 0.198), (2.627, 0.721)), "notes": ((0.540, 0.152), (1.516, 0.378)), "donut": ((0.466, 0.524), (6.073, 1.619)),
    "heart": ((0.603, 0.166), (2.361, 0.616)), "bunny": ((1.687, 0.830), (2.289, 0.617)), "treble": ((0.885, 0.245), (1.626, 0.427)),
    "rabbit-cookie": ((1.343, 0.397), (2.129, 0.566)),
]

private func testBM15LinearTranslationRotation() throws {
    // (a) direction average of the linear along force = beta P (v_n + v_t)/2 |V| for 3, 72 and 360 directions (1e-12);
    // (b) v_n = v_t: every direction the same along force, no lateral force; (c) the linear rigid-rotation damping torque
    // over I omega = k_n v_n + k_t v_t with k_n and k_t of an independent sum (1e-6) and of the A.1.2 table (+-0.001), normal
    // and deflated; (d) the default factors against the BFD alone: 1 m/s <= 1.02, 3 m/s <= 1.01, 0.1 m/s <= 1.10, 1 m/s
    // per-direction 0.5 C to 1.75 C, 1 and 3 m/s averages 1.007 and 1.002 (+-0.001); (e) registered with BM9's zeros.
    var lines: [String] = []
    for shape in bfdShapes {
        var parts: [String] = []
        for frame in [AssetFrame.normal, .deflated] {
            let linearOnly = BoundaryDragConfiguration(formDragShare: 1.0, leewardFraction: 1.0, tangentialRatio: 0.02, viscousNormalSpeed: 0.02, viscousTangentialSpeed: 0.2, rotationalDampingRate: 0.0)
            let body = try standardBody(shape, frame: frame, drag: linearOnly)
            let cubic = try standardBody(shape, frame: frame, drag: cubicDrag())
            let x0 = body.kernel.state.positions
            let ring = body.kernel.formDragOuterRing
            let perimeter = ring.indices.reduce(0.0) { $0 + (x0[ring[($1 + 1) % ring.count]] - x0[ring[$1]]).length }
            let beta = body.kernel.formDragBeta
            if frame == .normal {
                for count in [3, 72, 360] {
                    var sum = 0.0
                    for k in 0..<count {
                        let phi = Double(k) * 2.0 * Double.pi / Double(count) + 0.1
                        sum += translationCoefficients(body, phi: phi).along - translationCoefficients(cubic, phi: phi).along
                    }
                    let average = sum / Double(count) * body.dragC
                    let expected = beta * perimeter * (0.02 + 0.2) / 2.0
                    try expect(abs(average - expected) <= 1e-12 * expected + 1e-9 * body.dragC, "\(shape): linear direction average over \(count): \(average) vs \(expected)")
                }
                let isotropic = BoundaryDragConfiguration(formDragShare: 1.0, leewardFraction: 1.0, tangentialRatio: 0.02, viscousNormalSpeed: 0.003, viscousTangentialSpeed: 0.003, rotationalDampingRate: 0.0)
                let iso = try standardBody(shape, drag: isotropic)
                var alongs: [Double] = [], laterals: [Double] = []
                for k in 0..<12 {
                    let phi = Double(k) * 0.52
                    alongs.append(translationCoefficients(iso, phi: phi).along - translationCoefficients(cubic, phi: phi).along)
                    laterals.append(translationCoefficients(iso, phi: phi).lateral - translationCoefficients(cubic, phi: phi).lateral)
                }
                let spread = (alongs.max()! - alongs.min()!) / alongs.max()!
                try expect(spread <= 1e-9 && laterals.allSatisfy { abs($0) <= 1e-9 * alongs.max()! }, "\(shape): v_n = v_t must be isotropic: spread \(spread), lateral \(laterals.map { abs($0) }.max()!)")
                // (d) default factors
                func average(_ b: StandardBody, speed: Double) -> Double { (0..<72).reduce(0.0) { $0 + translationCoefficients(b, speed: speed, phi: Double($1) * 2.0 * Double.pi / 72.0).along } / 72.0 }
                let r1 = average(iso, speed: 1.0) / average(cubic, speed: 1.0), r3 = average(iso, speed: 3.0) / average(cubic, speed: 3.0), r01 = average(iso, speed: 0.1) / average(cubic, speed: 0.1)
                let perDirection = (0..<72).map { translationCoefficients(iso, phi: Double($0) * 2.0 * Double.pi / 72.0).along }
                try expect(r1 <= 1.02 && r3 <= 1.01 && r01 <= 1.10 && perDirection.min()! >= 0.5 && perDirection.max()! <= 1.75, "\(shape): default factors \(r1) \(r3) \(r01), per direction \(perDirection.min()!)-\(perDirection.max()!)")
                try expect(abs(average(iso, speed: 1.0) - 1.007) <= 0.001 && abs(average(iso, speed: 3.0) - 1.002) <= 0.001, "\(shape): A.1.3 averages \(average(iso, speed: 1.0)) \(average(iso, speed: 3.0))")
                parts.append("r1=\(String(format: "%.4f", r1)),r3=\(String(format: "%.4f", r3)),r0.1=\(String(format: "%.4f", r01))")
            }
            // (c) rotation damping of the linear term: tau(omega) = A omega + B omega |omega|, A omega = (4 tau(w) - tau(2w))/2.
            let masses = body.masses
            let c = massCenter(x0, masses)
            let inertia = zip(x0, masses).reduce(0.0) { $0 + $1.1 * ($1.0 - c).lengthSquared }
            func linearRate(_ vn: Double, _ vt: Double) throws -> Double {
                let b = try standardBody(shape, frame: frame, drag: BoundaryDragConfiguration(formDragShare: 1.0, leewardFraction: 1.0, tangentialRatio: 0.02, viscousNormalSpeed: vn, viscousTangentialSpeed: vt, rotationalDampingRate: 0.0))
                let omega = 0.01
                func tau(_ w: Double) -> Double { bfdResponse(b.kernel, x0: x0) { i in let r = x0[i] - c; return Vec2(x: -r.y, y: r.x) * w }.torque }
                return -(4.0 * tau(omega) - tau(2.0 * omega)) / 2.0 / (inertia * omega)
            }
            let zeroRate = try linearRate(0.0, 0.0)
            let kn = (try linearRate(1.0, 0.0)) - zeroRate, kt = (try linearRate(0.0, 1.0)) - zeroRate
            var independentN = 0.0, independentT = 0.0
            body.kernel.forEachFormDragEndPoint(substepStart: x0) { vertex, normal, weight in
                let r = x0[vertex] - c
                let rot = Vec2(x: -r.y, y: r.x)
                independentN += weight * pow(Vec2.dot(normal, rot), 2)
                independentT += weight * pow(Vec2.cross(normal, rot), 2)
            }
            independentN /= inertia
            independentT /= inertia
            let table = bfdRotationTable[shape]!
            let tn = frame == .normal ? table.kn.0 : table.kn.1, tt = frame == .normal ? table.kt.0 : table.kt.1
            try expect(abs(kn - independentN) <= 1e-6 * independentN && abs(kt - independentT) <= 1e-6 * independentT, "\(shape) \(frame): k_n \(kn) vs \(independentN), k_t \(kt) vs \(independentT)")
            try expect(abs(kn - tn) <= 0.001 && abs(kt - tt) <= 0.001, "\(shape) \(frame): k_n \(kn) k_t \(kt) vs A.1.2 table \(tn) \(tt)")
            parts.append("\(frame.rawValue):kn=\(String(format: "%.4f", kn)),kt=\(String(format: "%.4f", kt))")
        }
        lines.append("\(shape):" + parts.joined(separator: ","))
    }
    print("BM15 " + lines.joined(separator: " "))
}

private func testBM16LowSpeedStructure() throws {
    // With the linear term and D_w: shifted-configuration invariance (1e-12); r = 0 gives energy and gradient 0; the K0
    // pattern and Schur rows equal phi_f = 0 (BM8, the default); the face-on end point with the linear term matches
    // v' = 2 m v0 / ((m + a h v_n) + sqrt((m + a h v_n)^2 + 4 a h m v0)) (1e-12). KernelTests 59/59 with the Kernel defaults
    // (v = 0, k_w = 0) are run separately.
    var random = LCG(state: 2026092416)
    var worstShift = 0.0
    for shape in ["round", "notes"] {
        let body = try standardBody(shape)
        let x0 = body.kernel.state.positions
        let v = smoothVelocities(body.kernel, random: &random, rms: 0.3)
        let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
        let shift = Vec2(x: -0.3, y: 0.7)
        let a = body.kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
        let b = body.kernel.formDragEvaluation(positions: x.map { $0 + shift }, substepStart: x0.map { $0 + shift }, h: bfdH)
        let scale = a.gradient.reduce(0.0) { max($0, $1.length) }
        worstShift = max(worstShift, zip(a.gradient, b.gradient).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / scale)
        let rest = body.kernel.formDragEvaluation(positions: x0, substepStart: x0, h: bfdH)
        try expect(rest.energy == 0.0 && rest.gradient.allSatisfy { $0 == .zero }, "\(shape): r = 0 with the low-speed terms must be 0")
    }
    try expect(worstShift <= 1e-12, "shift invariance with the low-speed terms: \(worstShift)")
    var worst = 0.0
    for (a, m, v0, vn) in [(2e-4, 1e-4, 1.0, 0.003), (1e-3, 3e-5, 0.05, 0.02), (5e-5, 2e-3, 0.3, 0.2)] {
        let h = bfdH
        let n = Vec2(x: 1.0, y: 0.0)
        let b = m + a * h * vn
        let analytic = 2.0 * m * v0 / (b + sqrt(b * b + 4.0 * a * h * m * v0))
        let drag = BoundaryFormDrag.evaluate(relative: n * (analytic * h), normal: n, weight: a, lambda: 1.0, kappa: 0.02, viscousNormal: vn, viscousTangential: vn, h: h)
        worst = max(worst, abs(m / (h * h) * (analytic * h - v0 * h) + drag.gradient.x) / (m / h * v0))
    }
    try expect(worst <= 1e-12, "end point with the linear term: \(worst)")
    print("BM16 shift=\(worstShift) restZero=true patternAsBM8=true endPointLinear=\(worst)")
}

private func testBM22RigidRotationDrag() throws {
    // D_w (addendum A.1.1), (a), (b) and (f) on the seven assets normal and deflated (design A.3.1; review E7), (c) to (e)
    // on round and notes: (a) energy and gradient against central differences, q against sum g.(x - x0) (1e-12); (b) rigid
    // translation q = 0 and no force, rigid rotation no net force and torque -phi_f k_w I0 q / h; (c) grad D_w . dx = 2 D_w,
    // in the drag row and not in material; (d) a free round World (zero gravity) spinning at 0.3 rad/s decays faster than the
    // k_w = 0 control by phi_f k_w (1e-2) in the normal and deflated state; (e) without the row the gradient is in gradient
    // and baseGradient, one step differs from the row variant by less than the convergence tolerance, and the row appears for
    // k_w h > 0.02, with the row's curvature phi_f k_w I0 / h, slope and jacobian g (review E6) and the World's self-row
    // count unchanged by it, also when D_w is undefined (review M3); (f) the conservative evaluation at x = x0 gives 0.
    var random = LCG(state: 2026092422)
    var worstFD = 0.0, worstQ = 0.0, worstTranslation = 0.0, worstTorque = 0.0, worstIdentity = 0.0
    var lines: [String] = []
    for shape in bfdShapes {
        for frame in [AssetFrame.normal, .deflated] {
            for kw in [0.6, 5.0] {
                let drag = BoundaryDragConfiguration(formDragShare: 1.0, leewardFraction: 1.0, tangentialRatio: 0.02, viscousNormalSpeed: 0.0, viscousTangentialSpeed: 0.0, rotationalDampingRate: kw)
                let body = try standardBody(shape, frame: frame, drag: drag)
                let cubic = try standardBody(shape, frame: frame, drag: cubicDrag())
                let x0 = body.kernel.state.positions
                let masses = body.masses
                let v = smoothVelocities(body.kernel, random: &random, rms: 0.5)
                let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
                let full = body.kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
                let base = cubic.kernel.formDragEvaluation(positions: x, substepStart: x0, h: bfdH)
                let independent = rotationIncrement(x0: x0, x: x, masses: masses)
                let expectedEnergy = 0.5 * kw * independent.inertia / bfdH * independent.q * independent.q
                worstQ = max(worstQ, abs((full.energy - base.energy) - expectedEnergy) / expectedEnergy)
                // FD of D_w alone along random directions.
                for _ in 0..<4 {
                    let direction = x0.indices.map { _ in Vec2(x: random.next() - 0.5, y: random.next() - 0.5) }
                    let step = 1e-8
                    func rotationEnergy(_ s: Double) -> Double {
                        let y = x.indices.map { x[$0] + direction[$0] * s }
                        return body.kernel.formDragEvaluation(positions: y, substepStart: x0, h: bfdH).energy - cubic.kernel.formDragEvaluation(positions: y, substepStart: x0, h: bfdH).energy
                    }
                    let fd = (rotationEnergy(step) - rotationEnergy(-step)) / (2.0 * step)
                    let analytic = x.indices.reduce(0.0) { $0 + Vec2.dot(full.gradient[$1] - base.gradient[$1], direction[$1]) }
                    // Relative to |analytic|, but not below 1e-2 |grad D_w| |direction| (a direction almost orthogonal to the
                    // gradient, heart normal once the seven assets are run, leaves only rounding in the difference).
                    let gradientNorm = sqrt(x.indices.reduce(0.0) { $0 + (full.gradient[$1] - base.gradient[$1]).lengthSquared })
                    let directionNorm = sqrt(direction.reduce(0.0) { $0 + $1.lengthSquared })
                    worstFD = max(worstFD, abs(fd - analytic) / max(abs(analytic), 1e-2 * gradientNorm * directionNorm, 1e-30))
                }
                let power = x.indices.reduce(0.0) { $0 + Vec2.dot(full.gradient[$1] - base.gradient[$1], x[$1] - x0[$1]) }
                worstIdentity = max(worstIdentity, abs(power - 2.0 * expectedEnergy) / (2.0 * expectedEnergy))
                // (b) translation and rotation
                let c = massCenter(x0, masses)
                let shifted = x0.map { $0 + Vec2(x: 0.4, y: -0.2) * bfdH }
                let t = rotationIncrement(x0: x0, x: shifted, masses: masses)
                let tFull = body.kernel.formDragEvaluation(positions: shifted, substepStart: x0, h: bfdH), tBase = cubic.kernel.formDragEvaluation(positions: shifted, substepStart: x0, h: bfdH)
                let gSum = masses.indices.reduce(0.0) { $0 + masses[$1] * (x0[$1] - c).length / independent.inertia }
                worstTranslation = max(worstTranslation, abs(t.q) / (gSum * 0.45 * bfdH), zip(tFull.gradient, tBase.gradient).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / tBase.gradient.reduce(0.0) { max($0, $1.length) })
                let omega = 0.8
                let rotated = x0.map { p -> Vec2 in let r = p - c; return p + Vec2(x: -r.y, y: r.x) * (omega * bfdH) }
                let rFull = body.kernel.formDragEvaluation(positions: rotated, substepStart: x0, h: bfdH), rBase = cubic.kernel.formDragEvaluation(positions: rotated, substepStart: x0, h: bfdH)
                var net = Vec2.zero, torque = 0.0, scale = 0.0
                for i in x0.indices {
                    let f = (rFull.gradient[i] - rBase.gradient[i]) * -1.0
                    net += f
                    torque += Vec2.cross(x0[i] - c, f)
                    scale += f.length
                }
                let q = rotationIncrement(x0: x0, x: rotated, masses: masses).q
                let expectedTorque = -kw * independent.inertia * q / bfdH
                worstTorque = max(worstTorque, net.length / scale, abs(torque - expectedTorque) / abs(expectedTorque))
                // (f)
                let rest = body.kernel.formDragEvaluation(positions: x0, substepStart: x0, h: bfdH)
                try expect(rest.energy == 0.0 && rest.gradient.allSatisfy { $0 == .zero }, "\(shape): x = x0 must give 0")
            }
        }
    }
    try expect(worstFD <= 1e-6 && worstQ <= 1e-12 && worstIdentity <= 1e-12, "D_w: FD \(worstFD), closed q \(worstQ), 2D identity \(worstIdentity)")
    try expect(worstTranslation <= 1e-12 && worstTorque <= 1e-12, "D_w: translation \(worstTranslation), rotation torque \(worstTorque)")
    // (c) ledger: drag contains 2 D_w, material does not.
    do {
        let body = try standardBody("round", drag: .standard)
        let without = try standardBody("round", drag: BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: 0.0))
        let x0 = body.kernel.state.positions
        let v = smoothVelocities(body.kernel, random: &random, rms: 0.4)
        let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
        let a = try World(bodies: [body.kernel], configuration: WorldConfiguration(boundaryDrag: nil)).segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
        let b = try World(bodies: [without.kernel], configuration: WorldConfiguration(boundaryDrag: nil)).segmentLedger(x0: [x0], x1: [x], from: [], to: [], h: bfdH)
        let q = rotationIncrement(x0: x0, x: x, masses: body.masses)
        let twoD = 0.6 * q.inertia * q.q * q.q / bfdH
        try expect(abs((a.drag - b.drag) - twoD) <= 1e-9 * twoD && abs(a.material - b.material) <= 1e-9 * (abs(b.material) + a.drag), "ledger: drag difference \(a.drag - b.drag) vs 2 D_w \(twoD), material \(a.material) vs \(b.material)")
    }
    // (d) spin-down against the k_w = 0 control.
    for frame in [AssetFrame.normal, .deflated] {
        var rates: [Double] = []
        for kw in [0.6, 0.0] {
            var body = try standardBody("round", frame: frame, drag: nil)
            let masses = body.masses
            let c = massCenter(body.kernel.state.positions, masses)
            body.kernel.state.velocities = body.kernel.state.positions.map { p in let r = p - c; return Vec2(x: -r.y, y: r.x) * 0.3 }
            var world = try World(bodies: [body.kernel], configuration: WorldConfiguration(boundaryDrag: BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: kw)))
            func omega() -> Double {
                let s = world.bodies[0].kernel.state
                let cx = massCenter(s.positions, masses), cv = massCenter(s.velocities, masses)
                var l = 0.0, inertia = 0.0
                for i in masses.indices { let r = s.positions[i] - cx; l += masses[i] * Vec2.cross(r, s.velocities[i] - cv); inertia += masses[i] * r.lengthSquared }
                return l / inertia
            }
            let start = omega()
            for _ in 0..<30 {
                let result = world.step(gravity: .zero)
                try expect(result.stopReason.isSuccess, "spin-down \(frame): \(result.stopReason)")
            }
            rates.append(-log(omega() / start) / world.time)
        }
        let difference = rates[0] - rates[1]
        try expect(abs(difference / 0.6 - 1.0) <= 1e-2, "\(frame): decay rate difference \(difference) vs phi_f k_w 0.6 (rates \(rates))")
        lines.append("\(frame.rawValue):rate=\(String(format: "%.4f", rates[0])),control=\(String(format: "%.4f", rates[1])),diff/kw=\(String(format: "%.4f", difference / 0.6))")
    }
    // (e) row rule and gradient placement.
    do {
        let body = try standardBody("notes", drag: .standard)
        let without = try standardBody("notes", drag: BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: 0.0))
        let x0 = body.kernel.state.positions
        let v = smoothVelocities(body.kernel, random: &random, rms: 0.6)
        let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
        let a = dragBlocks(body.kernel, positions: x, substepStart: x0, h: bfdH).system, b = dragBlocks(without.kernel, positions: x, substepStart: x0, h: bfdH).system
        var worstPlacement = 0.0
        let slopeScale = a.gradient.indices.reduce(0.0) { max($0, abs(a.gradient[$1] - b.gradient[$1])) }
        for dof in a.gradient.indices { worstPlacement = max(worstPlacement, abs((a.gradient[dof] - b.gradient[dof]) - (a.baseGradient[dof] - b.baseGradient[dof])) / slopeScale) }
        try expect(!body.kernel.rigidRotationDragUsesRow(h: bfdH) && a.lowRankRows.count == b.lowRankRows.count && worstPlacement <= 1e-12, "no row at k_w h = 2.5e-3 and the D_w gradient in baseGradient: \(worstPlacement)")
        let fast = try standardBody("notes", drag: BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: 5.0))
        let f = dragBlocks(fast.kernel, positions: x, substepStart: x0, h: bfdH).system
        try expect(fast.kernel.rigidRotationDragUsesRow(h: bfdH) && f.lowRankRows.count == b.lowRankRows.count + 1 && f.rigidRotationRows == 1 && a.rigidRotationRows == 0, "k_w h = 0.021 must add one row")
        // Review E6: the row is phi_f k_w I0 / h times g g^T with g_i = m_i perp(r_i0) / I0 (1e-12), its first derivative
        // phi_f k_w I0 q / h.
        // The D_w row is the one the variant without it lacks (the area and self-contact rows follow it).
        let rowIndex = b.lowRankRows.indices.first { i in
            f.lowRankRows[i].secondDerivative != b.lowRankRows[i].secondDerivative || f.lowRankRows[i].jacobian.count != b.lowRankRows[i].jacobian.count
        } ?? b.lowRankRows.count
        let row = f.lowRankRows[rowIndex]
        let masses = fast.masses
        let increment = rotationIncrement(x0: x0, x: x, masses: masses)
        let c0 = massCenter(x0, masses)
        let expectedCurvature = 5.0 * increment.inertia / bfdH
        var worstJacobian = 0.0, jacobianScale = 0.0
        var seen = Set<Int>()
        for entry in row.jacobian {
            let p = entry.dof / 2
            let r = x0[p] - c0
            let g = Vec2(x: -r.y, y: r.x) * (masses[p] / increment.inertia)
            let expected = entry.dof % 2 == 0 ? g.x : g.y
            worstJacobian = max(worstJacobian, abs(entry.value - expected))
            jacobianScale = max(jacobianScale, abs(expected))
            seen.insert(entry.dof)
        }
        let rowCurvature = abs(row.secondDerivative - expectedCurvature) / expectedCurvature
        let rowSlope = abs(row.firstDerivative - expectedCurvature * increment.q) / abs(expectedCurvature * increment.q)
        try expect(rowCurvature <= 1e-12 && rowSlope <= 1e-12 && worstJacobian <= 1e-12 * jacobianScale && seen.count == 2 * masses.filter { $0 > 0.0 }.count,
                   "D_w row: curvature \(row.secondDerivative) vs phi_f k_w I0/h \(expectedCurvature) (\(rowCurvature)), slope \(rowSlope), jacobian \(worstJacobian / jacobianScale), dofs \(seen.count)")
        lines.append("rowCurvature=\(rowCurvature) rowJacobian=\(worstJacobian / jacobianScale)")
        // Review M3: the World counts the D_w row it actually got. A regular body at k_w h = 0.021 has the same selfRows with
        // and without drag; a body whose D_w is undefined (one free particle: I0 = 0) builds no row and still has the same
        // selfRows.
        var degenerate = try handDisc(fixed: Set(0..<24), airDrag: 1e-2)
        try BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: 5.0).apply(to: &degenerate)
        for (label, kernel) in [("regular", fast.kernel), ("oneFreeParticle", degenerate)] {
            let world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: nil))
            let layout = world.makeLayout(bodyIndices: [0])
            let start = kernel.state.positions
            let moved = start.indices.map { kernel.state.inverseMasses[$0] > 0.0 ? start[$0] + Vec2(x: 0.3, y: -0.2) * bfdH : start[$0] }
            let positions = world.islandPositions(layout: layout, bodyPositions: [moved])
            let on = world.assemble(layout: layout, positions: positions, substepStart: [start], inertialTarget: [moved], h: bfdH)
            let off = world.assemble(layout: layout, positions: positions, substepStart: [start], inertialTarget: [moved], h: bfdH, includeDrag: false)
            try expect(kernel.rigidRotationDragUsesRow(h: bfdH) && on.counts.selfRows == off.counts.selfRows && on.counts.selfRows >= 0
                       && on.system.lowRankRows.count - off.system.lowRankRows.count == (label == "regular" ? 1 : 0),
                       "\(label): selfRows with drag \(on.counts.selfRows) vs without \(off.counts.selfRows), low-rank rows \(on.system.lowRankRows.count) vs \(off.system.lowRankRows.count)")
        }
        lines.append("selfRowsCounted=true")
        var moving = body.kernel
        moving.state.velocities = v
        var noRow = try World(bodies: [moving], configuration: WorldConfiguration(boundaryDrag: nil))
        moving.rigidRotationRowOverride = true
        var withRow = try World(bodies: [moving], configuration: WorldConfiguration(boundaryDrag: nil))
        _ = noRow.step(dt: bfdH, substeps: 1, gravity: .zero)
        _ = withRow.step(dt: bfdH, substeps: 1, gravity: .zero)
        let stepDifference = zip(noRow.bodies[0].kernel.state.positions, withRow.bodies[0].kernel.state.positions).reduce(0.0) { max($0, ($1.0 - $1.1).length) }
        try expect(stepDifference <= Kernel.globalMaterialCorrectionTolerance, "one step without and with the D_w row: \(stepDifference)")
        lines.append("rowStepDiff=\(stepDifference)m placement=\(worstPlacement)")
    }
    print("BM22 fd=\(worstFD) q=\(worstQ) identity=\(worstIdentity) translation=\(worstTranslation) torque=\(worstTorque) " + lines.joined(separator: " "))
}

private func testBM23WorldDefaults() throws {
    // The World default hands (v_n, v_t, k_w) = (0.003, 0.003, 0.6) to the Kernel when phi_f > 0; explicit values are kept;
    // phi_f = 0 with non-zero v and k_w assembles bitwise the same system as v = k_w = 0 and no low-speed energy; phi_f = 0.5
    // halves the D_w rate.
    let bare = try standardBody("round", drag: nil).kernel
    let world = try World(bodies: [bare], configuration: WorldConfiguration())
    let p = world.bodies[0].kernel.parameters
    try expect(p.formDragShare == 1.0 && p.leewardFraction == 1.0 && p.tangentialRatio == 0.02 && p.viscousNormalSpeed == 0.003 && p.viscousTangentialSpeed == 0.003 && p.rotationalDampingRate == 0.6, "World default parameters: \(p)")
    try expect(world.bodies[0].kernel.airDragCoefficients.allSatisfy { $0 == 0.0 } && world.bodies[0].kernel.formDragBeta > 0.0, "phi_f = 1: no decision 270 per-particle drag, BFD on")
    let explicit = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: BoundaryDragConfiguration(formDragShare: 1.0, viscousNormalSpeed: 0.01, rotationalDampingRate: 0.2)))
    let q = explicit.bodies[0].kernel.parameters
    try expect(q.viscousNormalSpeed == 0.01 && q.viscousTangentialSpeed == 0.003 && q.rotationalDampingRate == 0.2, "explicit values must be kept: \(q)")
    let off = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: .decision270)).bodies[0].kernel.parameters
    try expect(off.viscousNormalSpeed == 0.0 && off.rotationalDampingRate == 0.0, "phi_f = 0 defaults: \(off)")
    var loud = bare, quiet = bare
    try BoundaryDragConfiguration(formDragShare: 0.0, viscousNormalSpeed: 0.05, viscousTangentialSpeed: 0.05, rotationalDampingRate: 3.0).apply(to: &loud)
    try BoundaryDragConfiguration(formDragShare: 0.0, viscousNormalSpeed: 0.0, viscousTangentialSpeed: 0.0, rotationalDampingRate: 0.0).apply(to: &quiet)
    var random = LCG(state: 2026092423)
    let x0 = bare.state.positions
    let v = smoothVelocities(bare, random: &random, rms: 0.5)
    let x = x0.indices.map { x0[$0] + v[$0] * bfdH }
    let a = dragBlocks(loud, positions: x, substepStart: x0, h: bfdH).system, b = dragBlocks(quiet, positions: x, substepStart: x0, h: bfdH).system
    var hashA = FNV64(), hashB = FNV64()
    systemHash(a, into: &hashA)
    systemHash(b, into: &hashB)
    try expect(hashA.hex == hashB.hex && loud.formDragEvaluation(positions: x, substepStart: x0, h: bfdH).energy == 0.0, "phi_f = 0: the low-speed terms must vanish bitwise")
    var half = bare
    try BoundaryDragConfiguration(formDragShare: 0.5, rotationalDampingRate: 0.6).apply(to: &half)
    try expect(abs(half.rigidRotationDragRate - 0.3) <= 1e-15 && half.airDragCoefficients.allSatisfy { $0 > 0.0 }, "phi_f = 0.5: D_w rate \(half.rigidRotationDragRate)")
    // Review E4: a body without air drag (C = 0, so beta = 0) is bitwise the same under the World default and
    // .decision270, spinning at 5 rad/s with a grab, a target move and a release (D_w must stay off with the BFD).
    func dragFree(_ drag: BoundaryDragConfiguration?) throws -> [String] {
        var kernel = try handDisc()
        let c = massCentroid(kernel.state).centroid
        kernel.state.velocities = kernel.state.positions.map { p in let r = p - c; return Vec2(x: -r.y, y: r.x) * 5.0 }
        var world = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: drag))
        var hashes: [String] = []
        for frame in 0..<20 {
            switch frame {
            case 3: world.beginHand(.grab, handGrabAt(world.bodies[0].kernel, vertex: 4), body: 0)
            case 6: world.moveHand(.grab, to: world.hands.anchors[HandKind.grab.rawValue][0]!.target + Vec2(x: 2e-3, y: 1e-3), body: 0)
            case 12: world.endHand(.grab, body: 0)
            default: break
            }
            let result = world.step(gravity: Vec2(x: 0.0, y: -gStandard))
            try expect(result.stopReason.isSuccess, "drag-free spin frame \(frame): \(result.stopReason)")
            hashes.append(stateHash(world) + " \(result.segments.map { "\($0.dragDissipation.bitPattern),\($0.handWork.bitPattern)" })")
        }
        return hashes
    }
    let freeDefault = try dragFree(.standard), freeIsotropic = try dragFree(.decision270)
    try expect(freeDefault == freeIsotropic, "C = 0: the World default must equal .decision270 bitwise (spin, grab, release)")
    // Review M1: a body without an outer ring (reference perimeter 0) keeps the whole C in the decision 270 coefficients
    // under the World default (bitwise the phi_f = 0 values, summing to C), with beta = 0 and no D_w.
    let ringless = try ringlessDisc(airDrag: 1e-2)
    let ringlessWorld = try World(bodies: [ringless], configuration: WorldConfiguration())
    let ringlessOff = try World(bodies: [ringless], configuration: WorldConfiguration(boundaryDrag: .decision270))
    let rk = ringlessWorld.bodies[0].kernel
    let ringlessTotal = rk.airDragCoefficients.reduce(0.0, +)
    try expect(rk.formDragReferencePerimeter == 0.0 && rk.formDragBeta == 0.0 && rk.rigidRotationDragRate == 0.0 && rk.airDragCoefficients == ringlessOff.bodies[0].kernel.airDragCoefficients
               && abs(ringlessTotal - 1e-2) <= 1e-15 && rk.needsDragCoupling, "ringless body under the World default: beta \(rk.formDragBeta), total 270 coefficient \(ringlessTotal) vs C 1e-2")
    // Review M2: invalid boundary drag values make World.init throw invalidParameters (no precondition), and the Kernel
    // pass-down leaves the Kernel unchanged.
    var invalidThrows = 0
    for invalid in [BoundaryDragConfiguration(formDragShare: 1.5), BoundaryDragConfiguration(leewardFraction: .nan), BoundaryDragConfiguration(rotationalDampingRate: -1.0), BoundaryDragConfiguration(viscousNormalSpeed: .infinity)] {
        do {
            _ = try World(bodies: [bare], configuration: WorldConfiguration(boundaryDrag: invalid))
        } catch KernelInputError.invalidParameters {
            invalidThrows += 1
        }
        var probe = bare
        do { try invalid.apply(to: &probe) } catch KernelInputError.invalidParameters {}
        try expect(probe.parameters.formDragShare == bare.parameters.formDragShare && probe.formDragBeta == bare.formDragBeta && probe.airDragCoefficients == bare.airDragCoefficients, "a rejected pass-down must leave the Kernel unchanged")
    }
    try expect(invalidThrows == 4, "invalid boundary drag must throw invalidParameters in World.init: \(invalidThrows)/4")
    print("BM23 defaults=(0.003,0.003,0.6) explicitKept=true phi0Bitwise=true halfRate=\(half.rigidRotationDragRate) ringless:beta=0,total270=\(ringlessTotal) invalidThrows=\(invalidThrows)/4 dragFreeDefaultBitwise=\(freeDefault.count)frames")
}

/// The hand disc without rings (reference perimeter 0; the Kernel accepts it): review M1.
private func ringlessDisc(airDrag: Double) throws -> Kernel {
    let boundary = circle(center: .zero, radius: 0.02, count: 24)
    let positions = boundary + [Vec2.zero]
    let c = boundary.count
    let triangles = try (0..<c).map { i in try TriangleShapeConstraint(i0: i, i1: (i + 1) % c, i2: c, referencePositions: positions, shearModulusMu2D: 60.0) }
    let area = abs(Geometry.signedArea(positions: positions, indices: Array(0..<c)))
    let reference = ReferenceShape(
        restPositions: positions, rings: [], distanceConstraints: [], angleConstraints: [],
        fillCurve: FillCurve(deflatedArea: area, normalArea: area, maxArea: area), neck: nil, triangleConstraints: triangles
    )
    return try Kernel(
        state: ParticleState(positions: positions, velocities: Array(repeating: .zero, count: positions.count), inverseMasses: Array(repeating: 1.0 / 2e-3, count: positions.count)),
        reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04)
    )
}

// MARK: Rotation settings and orientation hold gates BM17-BM21 (addendum A.2 and A.3.1)

private let lockedRotation = HandRotationSettings(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)

/// A hold on `kernel` at its current positions locked by `kind` (a move, or a grab at `vertex`).
private func lockedHold(_ kernel: Kernel, kind: HandKind, vertex: Int = 0) -> (hold: OrientationHold, anchor: HandAnchor) {
    let positions = kernel.state.positions
    var hold = OrientationHold.reference(positions: positions, inverseMasses: kernel.state.inverseMasses)
    let anchor = kind == .move ? HandAnchor.move(kernel: kernel, gravity: gStandard) : handGrabAt(kernel, vertex: vertex)
    hold.kindCoefficients[kind.rawValue] = hold.coefficients(for: kind, anchor: anchor, positions: positions)
    return (hold, anchor)
}

/// Dense gradient (2 per particle, dof 2p) of a P3Contribution.
private func contributionGradient(_ c: P3Contribution, count: Int) -> [Double] {
    var g = Array(repeating: 0.0, count: 2 * count)
    for entry in c.baseGradient { g[entry.dof] += entry.value }
    for row in c.rows { for entry in row.jacobian { g[entry.dof] += row.firstDerivative * entry.value } }
    return g
}

private func identityDOFs(_ count: Int) -> [Int] { (0..<count).map { 2 * $0 } }

/// Rigid map of `x` about its mass centroid: rotation alpha, scale s, then translation b.
private func rigidlyMoved(_ x: [Vec2], masses: [Double], alpha: Double, scale: Double, shift: Vec2) -> [Vec2] {
    let c = massCenter(x, masses)
    let (sn, cs) = (sin(alpha), cos(alpha))
    return x.map { p in let d = (p - c) * scale; return c + Vec2(x: cs * d.x - sn * d.y, y: sn * d.x + cs * d.y) + shift }
}

/// The runners' mass-weighted rigid-fit angle of `reference` onto `current`.
private func rigidFitAngle(current: [Vec2], reference: [Vec2], masses: [Double]) -> Double {
    let cx = massCenter(current, masses), cr = massCenter(reference, masses)
    var s = 0.0, c = 0.0
    for i in current.indices where masses[i] > 0.0 {
        let r = reference[i] - cr, x = current[i] - cx
        s += masses[i] * Vec2.cross(r, x)
        c += masses[i] * Vec2.dot(r, x)
    }
    return atan2(s, c)
}

private func wrapped(_ a: Double) -> Double { atan2(sin(a), cos(a)) }

/// Full Hessian column of E_OH + D_OH (analytic, addendum A.2.5): E''(delta) grad theta grad theta^T + E'(delta) grad^2 theta
/// plus the same for the damping, applied to the unit vector of coordinate `coordinate`.
private func holdHessianColumn(_ hold: OrientationHold, x: [Vec2], target: Double, piece: OrientationPiece?, coordinate: Int) -> [Double] {
    let z = hold.z(x)
    let zz = z.lengthSquared
    let delta = OrientationHold.wrappedDifference(z, target)
    let k = hold.coefficients
    let rho = 2.0 * abs(sin(0.5 * delta))
    let rc = k.torqueCap / k.stiffness
    let h1 = Huber.slope(rho, stiffness: k.stiffness, cap: k.torqueCap), h2 = rho <= rc ? k.stiffness : 0.0
    let sign: Double = delta > 0.0 ? 1.0 : (delta < 0.0 ? -1.0 : 0.0)
    var first = h1 * sign * cos(0.5 * delta)
    var second = h2 * pow(cos(0.5 * delta), 2) + h1 * (-rho / 4.0)
    if let piece {
        let u = hold.pieceIncrement(x, piece: piece)
        let d = hold.damping(u: u, h: piece.h)
        first += d.slope
        second += d.curvature
    }
    // J rows: dC/dx_i = m r0_i, dS/dx_i = m perp(r0_i); g = d theta/dz = (-S, C)/|z|^2; H_arg of atan2.
    let g = Vec2(x: -z.y / zz, y: z.x / zz)
    let hcc = 2.0 * z.x * z.y / (zz * zz), hss = -hcc, hcs = (z.y * z.y - z.x * z.x) / (zz * zz)
    let p = coordinate / 2, axis = coordinate % 2
    guard let k0 = hold.particles.firstIndex(of: p) else { return Array(repeating: 0.0, count: 2 * x.count) }
    let r0 = hold.reference[k0], m = hold.masses[k0]
    let jc = (axis == 0 ? r0.x : r0.y) * m, js = (axis == 0 ? -r0.y : r0.x) * m
    let gTe = g.x * jc + g.y * js
    let harg = Vec2(x: hcc * jc + hcs * js, y: hcs * jc + hss * js)
    var column = Array(repeating: 0.0, count: 2 * x.count)
    for (kk, q) in hold.particles.enumerated() {
        let r = hold.reference[kk], mq = hold.masses[kk]
        for ax in 0..<2 {
            let jcq = (ax == 0 ? r.x : r.y) * mq, jsq = (ax == 0 ? -r.y : r.x) * mq
            let gq = g.x * jcq + g.y * jsq
            column[2 * q + ax] = second * gq * gTe + first * (jcq * harg.x + jsq * harg.y)
        }
    }
    return column
}

private func testBM17OrientationAngle() throws {
    // Seven assets x 20 random configurations (rotation, scale, translation, 1 cm noise): grad theta and grad E_OH (+ D_OH)
    // against central differences; the full Hessian against the difference of the analytic gradient on 12 coordinates;
    // translation invariance and rotation equivariance of theta; zero net force and torque -dE/dtheta; theta equals the
    // runners' rigid fit; E = H(2 |sin(delta/2)|) and E(theta_g + 2 pi) = E(theta_g); the dropped Gauss-Newton part within
    // (3 tau_max / 2 + tau_d) h^2 I_p / |z|^2 of M/h^2; the force field's M^-1 cosine with the current rigid rotation = kappa.
    var random = LCG(state: 2026092417)
    var worstTheta = 0.0, worstGradient = 0.0, worstHessian = 0.0, worstInvariance = 0.0, worstForce = 0.0, worstFit = 0.0
    var worstChord = 0.0, worstPeriod = 0.0, worstDropped = 0.0, worstCosine = 0.0
    var worstLabel = "", hessianLabel = ""
    for shape in bfdShapes {
        let body = try standardBody(shape)
        let (hold, _) = lockedHold(body.kernel, kind: .move)
        let X = body.kernel.state.positions
        let masses = body.masses
        let count = X.count
        let k = hold.coefficients
        for trial in 0..<20 {
            var x = rigidlyMoved(X, masses: masses, alpha: 2.0 * Double.pi * random.next(), scale: 0.8 + 0.4 * random.next(), shift: Vec2(x: random.next() - 0.5, y: random.next() - 0.5))
            x = x.map { $0 + Vec2(x: random.next() - 0.5, y: random.next() - 0.5) * 0.02 }
            let theta = hold.angle(x)
            // Huber state of the spring: inside, near the kink inside, beyond the kink (by target choice).
            let rc = k.torqueCap / k.stiffness
            let kinkAngle = rc < 2.0 ? 2.0 * asin(0.5 * rc) : Double.pi
            let deltaWanted = [0.5 * kinkAngle, 0.9 * kinkAngle, min(1.3 * kinkAngle, 3.0)][trial % 3] * (trial % 2 == 0 ? 1.0 : -1.0)
            let target = theta - deltaWanted
            let x0 = rigidlyMoved(x, masses: masses, alpha: 0.02 * (random.next() - 0.5), scale: 1.0, shift: .zero)
            let piece = OrientationPiece(startZ: hold.z(x0), targetStep: 0.004, target: target, h: bfdH)
            let dofs = identityDOFs(count)
            func energy(_ y: [Vec2]) -> Double { hold.contribution(positions: y, offset: 0, dofByParticle: dofs, target: target, piece: piece).energy }
            func gradient(_ y: [Vec2]) -> [Double] { contributionGradient(hold.contribution(positions: y, offset: 0, dofByParticle: dofs, target: target, piece: piece), count: count) }
            let g = gradient(x)
            let gTheta = hold.angleGradient(x)
            // Steps: 1e-7 m for theta and the gradient differences, 1e-6 m for the energy (near delta = pi the gradient is small
            // against E, and the difference is rounding-limited).
            let step = 1e-7, energyStep = 1e-6
            let gScale = g.reduce(0.0) { max($0, abs($1)) }, tScale = gTheta.reduce(0.0) { max($0, $1.length) }
            for _ in 0..<12 {
                let p = Int(random.next() * Double(count)) % count, axis = random.next() < 0.5 ? 0 : 1
                var plus = x, minus = x
                let d = axis == 0 ? Vec2(x: step, y: 0.0) : Vec2(x: 0.0, y: step)
                plus[p] += d
                minus[p] -= d
                let fdTheta = wrapped(hold.angle(plus) - hold.angle(minus)) / (2.0 * step)
                worstTheta = max(worstTheta, abs(fdTheta - (axis == 0 ? gTheta[p].x : gTheta[p].y)) / tScale)
                var ePlus = x, eMinus = x
                ePlus[p] += d * (energyStep / step)
                eMinus[p] -= d * (energyStep / step)
                let gradientError = abs((energy(ePlus) - energy(eMinus)) / (2.0 * energyStep) - g[2 * p + axis]) / gScale
                if gradientError > worstGradient { worstGradient = gradientError; worstLabel = "\(shape)/\(trial % 3)/E" }
                let gp = gradient(plus), gm = gradient(minus)
                let column = holdHessianColumn(hold, x: x, target: target, piece: piece, coordinate: 2 * p + axis)
                // Scale of the Hessian matrix (a column of a light knot vertex is tiny against the rounding of the difference).
                let hScale = max(column.reduce(0.0) { max($0, abs($1)) }, (k.stiffness + k.damping / bfdH) * tScale * tScale)
                for i in column.indices {
                    let e = abs((gp[i] - gm[i]) / (2.0 * step) - column[i]) / hScale
                    if e > worstHessian { worstHessian = e; hessianLabel = "\(shape)/\(trial % 3)/H" }
                }
            }
            let shifted = x.map { $0 + Vec2(x: 0.37, y: -0.61) }
            let alpha = 0.9
            worstInvariance = max(worstInvariance, abs(wrapped(hold.angle(shifted) - theta)), abs(wrapped(hold.angle(rigidlyMoved(x, masses: masses, alpha: alpha, scale: 1.0, shift: .zero)) - theta - alpha)))
            // Spring only: net force and torque about the current centroid.
            let spring = contributionGradient(hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: target, piece: nil), count: count)
            let slope = hold.spring(delta: OrientationHold.wrappedDifference(hold.z(x), target)).slope
            let c = massCenter(x, masses)
            var net = Vec2.zero, torque = 0.0, forceScale = 0.0
            for i in 0..<count {
                let f = Vec2(x: -spring[2 * i], y: -spring[2 * i + 1])
                net += f
                torque += Vec2.cross(x[i] - c, f)
                forceScale += f.length
            }
            worstForce = max(worstForce, net.length / forceScale, abs(torque + slope) / abs(slope))
            worstFit = max(worstFit, abs(wrapped(theta - rigidFitAngle(current: x, reference: X, masses: masses))))
            let delta = OrientationHold.wrappedDifference(hold.z(x), target)
            let chord = Huber.value(2.0 * abs(sin(0.5 * delta)), stiffness: k.stiffness, cap: k.torqueCap)
            let e = hold.energy(x, target: target)
            worstChord = max(worstChord, abs(e - chord) / chord)
            worstPeriod = max(worstPeriod, abs(hold.energy(x, target: target + 2.0 * Double.pi) - e) / e)
            // Dropped part (z space): (H' rho'') g g^T + (E' + D') H_arg with the damping saturated, norm times h^2 I_p.
            let z = hold.z(x)
            let zz = z.lengthSquared
            let rho = 2.0 * abs(sin(0.5 * delta))
            let h1 = Huber.slope(rho, stiffness: k.stiffness, cap: k.torqueCap)
            let a = h1 * (-rho / 4.0)
            let eprime = slope + k.dampingCap
            let gv = Vec2(x: -z.y / zz, y: z.x / zz)
            let m11 = a * gv.x * gv.x + eprime * 2.0 * z.x * z.y / (zz * zz)
            let m22 = a * gv.y * gv.y - eprime * 2.0 * z.x * z.y / (zz * zz)
            let m12 = a * gv.x * gv.y + eprime * (z.y * z.y - z.x * z.x) / (zz * zz)
            let norm = abs(0.5 * (m11 + m22)) + sqrt(0.25 * (m11 - m22) * (m11 - m22) + m12 * m12)
            let bound = (1.5 * k.torqueCap + k.dampingCap) / zz
            worstDropped = max(worstDropped, norm / bound)
            // Cosine in the M^-1 metric between grad theta and the current rigid rotation field.
            var dot = 0.0, gNorm = 0.0, wNorm = 0.0
            for (kk, p) in hold.particles.enumerated() {
                let w = Vec2(x: -(x[p] - c).y, y: (x[p] - c).x)
                dot += Vec2.dot(gTheta[kk], w)
                gNorm += gTheta[kk].lengthSquared / masses[p]
                wNorm += masses[p] * w.lengthSquared
            }
            worstCosine = max(worstCosine, abs(dot / sqrt(gNorm * wNorm) - hold.correlation(x)))
        }
    }
    try expect(worstTheta <= 1e-6 && worstGradient <= 1e-6 && worstHessian <= 1e-6, "theta FD \(worstTheta), E FD \(worstGradient) (\(worstLabel)), Hessian \(worstHessian) (\(hessianLabel))")
    try expect(worstInvariance <= 1e-12 && worstForce <= 1e-12 && worstFit <= 1e-12, "invariance \(worstInvariance), force/torque \(worstForce), rigid fit \(worstFit)")
    try expect(worstChord <= 1e-15 && worstPeriod <= 1e-12 && worstDropped <= 1.0 && worstCosine <= 1e-12, "chord \(worstChord), period \(worstPeriod), dropped/bound \(worstDropped), cosine \(worstCosine)")
    print("BM17 thetaFD=\(worstTheta) energyFD=\(worstGradient) hessian=\(worstHessian) invariance=\(worstInvariance) forceTorque=\(worstForce) rigidFit=\(worstFit) chord=\(worstChord) period=\(worstPeriod) droppedOverBound=\(worstDropped) cosineKappa=\(worstCosine)")
}

private func testBM18OrientationRowsAndCoefficients() throws {
    // round, notes, donut and a 0.5 kg disc, move and grab (top vertex): k = 676 I_a, c = 46.8 I_a, tau_max = F max(l_p, l_a),
    // tau_d = F_d max(l_p, l_a) (I_a = I_p for a move, F = M g for the disc); one spring row with curvature k cos^2(delta/2) in
    // the quadratic segment (donut move also at 100, 120, 130 deg), no row beyond the kink and at delta = pi (gradient 0
    // there, in baseGradient beyond the kink), the gradient continuous across the kink (1e-9), the damping row c/h, rows only
    // on free particles, the K0 pattern unchanged.
    var lines: [String] = []
    let disc = try fanKernel(boundary: circle(center: .zero, radius: 0.05, count: 24), center: .zero, mu: 60.0, mass: 0.5 / 25.0, fixed: [], tau: 0.04)
    let pinnedDisc = try fanKernel(boundary: circle(center: .zero, radius: 0.05, count: 24), center: .zero, mu: 60.0, mass: 0.5 / 25.0, fixed: [0], tau: 0.04)
    var cases: [(String, Kernel)] = []
    for shape in ["round", "notes", "bunny", "donut"] { cases.append((shape, try standardBody(shape).kernel)) }
    cases.append(("disc0.5kg", disc))
    for (name, kernel) in cases {
        let top = kernel.reference.rings[0].indices.max { kernel.state.positions[$0].y < kernel.state.positions[$1].y }!
        for kind in [HandKind.move, .grab] {
            let (hold, anchor) = lockedHold(kernel, kind: kind, vertex: top)
            let x = kernel.state.positions
            let masses = x.indices.map { kernel.state.inverseMasses[$0] > 0.0 ? 1.0 / kernel.state.inverseMasses[$0] : 0.0 }
            let mass = masses.reduce(0.0, +)
            let c = massCenter(x, masses)
            let ip = zip(x, masses).reduce(0.0) { $0 + $1.1 * ($1.0 - c).lengthSquared }
            let la = kind == .move ? 0.0 : (anchor.anchor(positions: x) - c).length
            let ia = ip + mass * la * la
            let arm = max(sqrt(ip / mass), la)
            let force = max(2.0, mass * gStandard)
            let k = hold.coefficients
            try expect(abs(anchor.forceCap - force) <= 1e-12 * force, "\(name): F \(anchor.forceCap) vs max(2 N, M g) \(force)")
            try expect(abs(k.stiffness - 676.0 * ia) <= 1e-12 * k.stiffness && abs(k.damping - 46.8 * ia) <= 1e-12 * k.damping
                       && abs(k.torqueCap - force * arm) <= 1e-12 * k.torqueCap && abs(k.dampingCap - force * arm) <= 1e-12 * k.dampingCap,
                       "\(name) \(kind): coefficients \(k) vs I_a \(ia), arm \(arm), F \(force)")
            let dofs = identityDOFs(x.count)
            let theta = hold.angle(x)
            let rc = k.torqueCap / k.stiffness
            let kink = rc < 2.0 ? 2.0 * asin(0.5 * rc) : Double.pi
            var quadratic = [0.5 * kink]
            if name == "donut" && kind == .move { quadratic += [100.0, 120.0, 130.0].map { $0 * Double.pi / 180.0 } }
            for delta in quadratic {
                let contribution = hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta - delta, piece: nil)
                let actual = OrientationHold.wrappedDifference(hold.z(x), theta - delta)
                try expect(contribution.rows.count == 1 && contribution.baseGradient.isEmpty && abs(contribution.rows[0].secondDerivative - k.stiffness * pow(cos(0.5 * actual), 2)) <= 1e-12 * k.stiffness
                           && contribution.rows[0].secondDerivative > 0.0, "\(name) \(kind) delta \(delta): one row with k cos^2(delta/2)")
            }
            if kink < Double.pi {
                let beyond = hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta - min(1.3 * kink, 3.0), piece: nil)
                try expect(beyond.rows.isEmpty && !beyond.baseGradient.isEmpty, "\(name) \(kind): beyond the kink no row, gradient in baseGradient")
                let deltaC = 2.0 * asin(0.5 * rc)
                let inside = contributionGradient(hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta - 2.0 * asin(0.5 * rc * (1.0 - 1e-12)), piece: nil), count: x.count)
                let outside = contributionGradient(hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta - 2.0 * asin(0.5 * rc * (1.0 + 1e-12)), piece: nil), count: x.count)
                let scale = inside.reduce(0.0) { max($0, abs($1)) }
                let jump = zip(inside, outside).reduce(0.0) { max($0, abs($1.0 - $1.1)) } / scale
                try expect(jump <= 1e-9, "\(name) \(kind): gradient jump at the kink \(jump) (delta_c \(deltaC))")
            }
            let opposite = hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta + Double.pi, piece: nil)
            let oppositeGradient = contributionGradient(opposite, count: x.count).reduce(0.0) { max($0, abs($1)) }
            let thetaScale = hold.angleGradient(x).reduce(0.0) { max($0, $1.length) }
            try expect(opposite.rows.isEmpty && oppositeGradient <= 1e-12 * k.torqueCap * thetaScale, "\(name) \(kind): delta = pi must have no row and gradient 0: \(oppositeGradient)")
            let piece = OrientationPiece(startZ: hold.z(rigidlyMoved(x, masses: masses, alpha: -1e-4, scale: 1.0, shift: .zero)), targetStep: 0.0, target: theta, h: bfdH)
            let damped = hold.contribution(positions: x, offset: 0, dofByParticle: dofs, target: theta, piece: piece)
            try expect(damped.rows.contains { abs($0.secondDerivative - k.damping / bfdH) <= 1e-12 * k.damping / bfdH }, "\(name) \(kind): damping row c/h")
            lines.append("\(name)-\(kind == .move ? "move" : "grab"):la=\(String(format: "%.4f", la)),Ia/Ip=\(String(format: "%.3f", ia / ip)),k=\(String(format: "%.4f", k.stiffness)),tau=\(String(format: "%.4f", k.torqueCap)),kink=\(String(format: "%.1f", kink * 180.0 / Double.pi))deg")
        }
    }
    let (pinnedHold, _) = lockedHold(pinnedDisc, kind: .move)
    let pinnedRows = pinnedHold.contribution(positions: pinnedDisc.state.positions, offset: 0, dofByParticle: pinnedDisc.state.inverseMasses.indices.map { pinnedDisc.state.inverseMasses[$0] > 0.0 ? 2 * $0 : -1 }, target: 0.3, piece: nil)
    try expect(!pinnedHold.particles.contains(0) && pinnedRows.rows.allSatisfy { $0.jacobian.allSatisfy { $0.dof >= 0 && $0.dof != 0 && $0.dof != 1 } }, "rows only on free particles")
    let locked = try World(bodies: [disc], configuration: WorldConfiguration(boundaryDrag: .decision270, handRotation: lockedRotation))
    let free = try World(bodies: [disc], configuration: WorldConfiguration(boundaryDrag: .decision270))
    try expect(locked.makeLayout(bodyIndices: [0]).rowDOFs == free.makeLayout(bodyIndices: [0]).rowDOFs, "K0 pattern unchanged by the settings")
    let island = try orientationIslandOffsets()
    print("BM18 " + lines.joined(separator: " ") + " freeOnly=true patternUnchanged=true " + island)
}

/// Review E1: the hold of a body that is not first in its island. (a) A two-body island layout with only body 1 locked:
/// `addOrientationTerms` puts exactly the rows and energy of the single-body contribution on body 1's island DOFs, and
/// with both locked each body's rows stay on its own DOFs. (b) Two discs pressed together by two locked moves share an
/// island; body 1 starts spinning at 20 rad/s: its peak turn stays within 1.5 times that of the same disc alone and decays
/// to at most 20 % of the peak.
private func orientationIslandOffsets() throws -> String {
    let first = try handDisc(center: .zero), second = try handDisc(center: Vec2(x: 0.0401, y: 0.0))
    var world = try World(bodies: [first, second], configuration: WorldConfiguration(boundaryDrag: .decision270, handRotation: lockedRotation))
    world.beginHand(.move, HandAnchor.move(kernel: second, gravity: gStandard), body: 1)
    try expect(world.hands.orientation[0] == nil && world.hands.orientation[1] != nil, "only body 1 holds")
    let layout = world.makeLayout(bodyIndices: [0, 1])
    let masses = second.state.inverseMasses.map { 1.0 / $0 }
    let turned = rigidlyMoved(second.state.positions, masses: masses, alpha: 0.2, scale: 1.0, shift: .zero)
    let positions = world.islandPositions(layout: layout, bodyPositions: [first.state.positions, turned])
    func empty(_ count: Int) -> GlobalEnergySystem {
        GlobalEnergySystem(energy: 0.0, gradient: Array(repeating: 0.0, count: count), baseGradient: Array(repeating: 0.0, count: count), rows: [], baseDiagonal: Array(repeating: 0.0, count: count), dragOffDiagonal: Array(repeating: 0.0, count: count / 2), lowRankRows: [])
    }
    var system = empty(layout.dofCount)
    world.addOrientationTerms(layout: layout, positions: positions, to: &system)
    let hold = world.hands.orientation[1]!
    let alone = hold.contribution(positions: turned, offset: 0, dofByParticle: identityDOFs(turned.count), target: world.hands.orientationTarget[1], piece: nil)
    let bodyDOF: (Int) -> Int = { layout.dofByParticle[layout.particleOffsets[1] + $0] }
    try expect(!alone.rows.isEmpty && system.lowRankRows.count == alone.rows.count && system.energy == alone.energy, "body 1 rows \(system.lowRankRows.count) vs \(alone.rows.count), energy \(system.energy) vs \(alone.energy)")
    for (row, reference) in zip(system.lowRankRows, alone.rows) {
        let expected = reference.jacobian.map { GlobalEnergyJacobianEntry(dof: bodyDOF($0.dof / 2) + $0.dof % 2, value: $0.value) }
        try expect(row.secondDerivative == reference.secondDerivative && row.firstDerivative == reference.firstDerivative
                   && row.jacobian.map(\.dof) == expected.map(\.dof) && row.jacobian.map(\.value) == expected.map(\.value),
                   "body 1 rows must sit on body 1's island DOFs")
    }
    world.beginHand(.move, HandAnchor.move(kernel: first, gravity: gStandard), body: 0)
    var both = empty(layout.dofCount)
    world.addOrientationTerms(layout: layout, positions: positions, to: &both)
    let ranges = [0, 1].map { k in Set((0..<layout.particleCounts[k]).map { layout.dofByParticle[layout.particleOffsets[k] + $0] }.filter { $0 >= 0 }.flatMap { [$0, $0 + 1] }) }
    let owners = both.lowRankRows.map { row -> Int in ranges[0].isSuperset(of: row.jacobian.map(\.dof)) ? 0 : (ranges[1].isSuperset(of: row.jacobian.map(\.dof)) ? 1 : -1) }
    try expect(owners.filter { $0 == 1 }.count == alone.rows.count && !owners.contains(-1), "both locked: every row on one body's DOFs, body 1 keeps its rows: \(owners)")
    // (b) pressed pair against the single disc.
    func spinning(_ kernel: Kernel) -> Kernel {
        var k = kernel
        let c = massCentroid(k.state).centroid
        k.state.velocities = k.state.positions.map { p in let r = p - c; return Vec2(x: -r.y, y: r.x) * 20.0 }
        return k
    }
    func run(pair: Bool) throws -> (peak: Double, final: Double, merged: Int) {
        let kernels = pair ? [first, spinning(second)] : [spinning(second)]
        var w = try World(bodies: kernels, configuration: WorldConfiguration(boundaryDrag: .decision270, handRotation: lockedRotation))
        let spinner = pair ? 1 : 0
        if pair {
            w.beginHand(.move, HandAnchor.move(kernel: first, gravity: gStandard), body: 0)
            w.moveHand(.move, to: w.hands.anchors[HandKind.move.rawValue][0]!.target + Vec2(x: 2e-3, y: 0.0), body: 0)
        }
        w.beginHand(.move, HandAnchor.move(kernel: kernels[spinner], gravity: gStandard), body: spinner)
        if pair { w.moveHand(.move, to: w.hands.anchors[HandKind.move.rawValue][1]!.target + Vec2(x: -2e-3, y: 0.0), body: 1) }
        var peak = 0.0, last = 0.0, merged = 0
        for frame in 0..<60 {
            let result = w.step(gravity: .zero)
            try expect(result.stopReason.isSuccess, "\(pair ? "pair" : "single") frame \(frame): \(result.stopReason)")
            merged += result.segments.filter { $0.islands.contains([0, 1]) }.count
            last = abs(w.hands.orientation[spinner]!.angle(w.bodies[spinner].kernel.state.positions))
            peak = max(peak, last)
        }
        return (peak, last, merged)
    }
    let pair = try run(pair: true), single = try run(pair: false)
    try expect(pair.merged >= 10 && pair.peak <= 1.5 * single.peak && pair.final <= 0.2 * pair.peak, "pressed pair: merged segments \(pair.merged), peak \(pair.peak) vs single \(single.peak), final \(pair.final)")
    return "island:rowsOnBody1=true pair(merged=\(pair.merged),peak=\(String(format: "%.2f", pair.peak * 180.0 / Double.pi))deg,final=\(String(format: "%.2f", pair.final * 180.0 / Double.pi))deg) single(peak=\(String(format: "%.2f", single.peak * 180.0 / Double.pi))deg)"
}

/// Expected orientation-hold booking of a solved piece (addendum A.2.7 closed forms): the switched energy given by the
/// caller (built by the test from the event, review E2), the target work and dissipation; the anchor part is added by the
/// caller.
private struct HoldBooking {
    var switched = 0.0
    var targetWork = 0.0
    var dissipation = 0.0
    var firstOrderGap = 0.0
}

private func holdBooking(after: World, segment: WorldSegmentDiagnostic, x0: [Vec2], x1: [Vec2], rate: Double, switched: Double) -> HoldBooking {
    var booking = HoldBooking()
    booking.switched = switched
    guard let hold = after.hands.orientation[0], let reading = segment.orientationReadings.first else { return booking }
    let step = rate * segment.h
    // The damping torque from the test's own relative turn u = theta(x1) - theta(x0) - Delta theta_g (not the World's
    // pieceIncrement), the spring torque from the reading.
    let u = wrapped(hold.angle(x1) - hold.angle(x0)) - step
    let dampingTorque = -hold.damping(u: u, h: segment.h).slope
    booking.targetWork = (reading.springTorque + dampingTorque) * step
    let gradient = hold.angleGradient(x1)
    var turn = 0.0
    for (k, p) in hold.particles.enumerated() { turn += Vec2.dot(gradient[k], x1[p] - x0[p]) }
    booking.dissipation = -dampingTorque * (turn - step)
    booking.firstOrderGap = abs(booking.dissipation - (-dampingTorque * u))
    return booking
}

/// Addendum A.2.4 coefficients of a locking input computed by the test (reference inertia I_p of `hold`, anchor and mass
/// centroid at `x`): k = 676 I_a, c = 46.8 I_a, tau = F max(l_p, l_a), tau_d = F_d max(l_p, l_a).
private func testCoefficients(_ hold: OrientationHold, kind: HandKind, anchor: HandAnchor, x: [Vec2]) -> OrientationCoefficients {
    let mass = hold.masses.reduce(0.0, +)
    var c = Vec2.zero
    for (k, p) in hold.particles.enumerated() { c += x[p] * hold.masses[k] }
    c = c / mass
    let la = kind == .move ? 0.0 : (anchor.anchor(positions: x) - c).length
    let ia = hold.polarInertia + mass * la * la
    let arm = max(sqrt(hold.polarInertia / mass), la)
    return OrientationCoefficients(stiffness: 676.0 * ia, damping: 46.8 * ia, torqueCap: anchor.forceCap * arm, dampingCap: anchor.dampingCap * arm)
}

/// E_OH of `hold`'s reference at x with the test's own coefficient set: Huber_{k, tau}(2 |sin(delta/2)|).
private func testHoldEnergy(_ hold: OrientationHold, coefficients: [OrientationCoefficients], x: [Vec2], target: Double) -> Double {
    guard let first = coefficients.first else { return 0.0 }
    let k = coefficients.dropFirst().reduce(first) { OrientationCoefficients(stiffness: max($0.stiffness, $1.stiffness), damping: max($0.damping, $1.damping), torqueCap: max($0.torqueCap, $1.torqueCap), dampingCap: max($0.dampingCap, $1.dampingCap)) }
    let delta = OrientationHold.wrappedDifference(hold.z(x), target)
    return Huber.value(2.0 * abs(sin(0.5 * delta)), stiffness: k.stiffness, cap: k.torqueCap)
}

private func testBM19OrientationLedger() throws {
    // Both settings "not allowed", zero gravity: grab (create), wind the target by the test channel, pin (remove), unpin
    // (new hold, 0), wind, switch to allowed (remove), back (create), move joins, wind, the grab leaves, wind, the move
    // releases (remove); then (review E2, E3) a move alone (create), wind, a grab joins at delta != 0, a regrab at another
    // vertex, wind, the grab leaves, the move releases. Per piece (one substep per frame): hand work = anchor switch energies
    // + OH switch energy + (tau_spring + tau_damp)(x1) Delta theta_g, hand dissipation = anchor part - tau_damp(x1)(grad
    // theta(x1).dx - Delta theta_g). The switch energy is built by the test from the event (its own A.2.4 coefficients,
    // element-wise maximum and Huber energy of the hold before the event), never from the World's switch flags; the grab
    // joining the move hold books |switch| >= 1e-6 J; after the regrab the grab coefficients are those of the new anchor.
    // The removals book -E_OH(x0) >= 1e-4 J at |delta(x0)| >= 10 deg; one hold per body; after the release the hold is gone
    // and the hands are idle; the committed World stores E_OH and not D_OH. The event sequence at 8 and 16 substeps: residual
    // first order and the balance does not close without the OH work. Variants (review M7, E7): the soft disc with
    // .decision270 (no drag), the soft disc with air drag under the World default (BFD, linear terms, D_w without a row) and
    // with k_w = 5/s and the D_w row at every substep count, and round (the design's asset) under the World default.
    enum Event { case grab, wind, stop, pin, unpin, allow, lock, move, endGrab, endMove, moveAlone, grabJoin, regrab, none }
    let events: [Event] = [.grab, .wind, .stop, .pin, .unpin, .wind, .stop, .allow, .lock, .move, .wind, .stop, .endGrab, .wind, .stop, .endMove, .none,
                           .moveAlone, .wind, .stop, .grabJoin, .regrab, .wind, .stop, .endGrab, .endMove, .none]
    let windRate = 60.0
    struct Variant { let label: String; let kernel: () throws -> Kernel; let drag: BoundaryDragConfiguration?; let grabVertex: Int; let regrabVertex: Int }
    let rowDrag = BoundaryDragConfiguration(formDragShare: 1.0, rotationalDampingRate: 5.0)
    let variants = [
        Variant(label: "disc270", kernel: { try handDisc() }, drag: .decision270, grabVertex: 6, regrabVertex: 12),
        Variant(label: "discDefault", kernel: { try handDisc(airDrag: 1e-2) }, drag: .standard, grabVertex: 6, regrabVertex: 12),
        // k_w = 5/s builds the row at h = 1/120 (k_w h = 0.042); the test switch keeps it at 8 and 16 substeps as well.
        Variant(label: "discRow", kernel: { var k = try handDisc(airDrag: 1e-2); k.rigidRotationRowOverride = true; return k }, drag: rowDrag, grabVertex: 6, regrabVertex: 12),
        Variant(label: "round", kernel: { try standardBody("round", drag: nil).kernel }, drag: .standard, grabVertex: 6, regrabVertex: 40),
    ]
    var summary: [String] = []
    for variant in variants {
        func apply(_ event: Event, to world: inout World, anchors: inout [HandKind: HandAnchor]) -> Double {
            let kernel = world.bodies[0].kernel
            switch event {
            case .grab, .grabJoin, .regrab:
                let grab = handGrabAt(kernel, vertex: event == .regrab ? variant.regrabVertex : variant.grabVertex)
                anchors[.grab] = grab
                world.beginHand(.grab, grab, body: 0)
            case .move, .moveAlone:
                let move = HandAnchor.move(kernel: kernel, gravity: gStandard)
                anchors[.move] = move
                world.beginHand(.move, move, body: 0)
            case .wind: world.setOrientationTargetRate(windRate, body: 0); return windRate
            case .stop: world.setOrientationTargetRate(0.0, body: 0)
            case .pin: world.setPinned(true, body: 0)
            case .unpin: world.setPinned(false, body: 0)
            case .allow: world.setHandRotation(.allowed)
            case .lock: world.setHandRotation(lockedRotation)
            case .endGrab: world.endHand(.grab, body: 0); anchors[.grab] = nil
            case .endMove: world.endHand(.move, body: 0); anchors[.move] = nil
            case .none: break
            }
            return 0.0
        }
        /// The test's expectation of the switch energy of `event` from the hold and target before it (addendum A.2.7):
        /// creation 0, removal -E_old(x0), a join, leave or regrab E(x0; test coefficients after) - E(x0; before), with the
        /// locking set after the event given by the test's own reading of the event.
        func expectedSwitch(_ event: Event, old: OrientationHold?, oldTarget: Double, x0: [Vec2], anchors: [HandKind: HandAnchor], pinned: Bool) throws -> (energy: Double, coefficients: OrientationCoefficients?) {
            guard let old else { return (0.0, nil) }
            let before = old.energy(x0, target: oldTarget)
            try expect(abs(testHoldEnergy(old, coefficients: old.kindCoefficients.compactMap { $0 }, x: x0, target: oldTarget) - before) <= 1e-12 * max(before, 1e-18), "\(variant.label) \(event): the test's energy of the hold before the event")
            var kinds: [HandKind: OrientationCoefficients] = [:]
            for kind in HandKind.allCases { if let c = old.kindCoefficients[kind.rawValue] { kinds[kind] = c } }
            var renewed: OrientationCoefficients?
            switch event {
            case .pin: kinds[.grab] = nil
            case .allow: kinds = [:]
            case .endMove: kinds[.move] = nil
            case .endGrab: kinds[.grab] = nil
            case .move, .moveAlone: kinds[.move] = testCoefficients(old, kind: .move, anchor: anchors[.move]!, x: x0)
            case .grab, .grabJoin, .regrab:
                renewed = testCoefficients(old, kind: .grab, anchor: anchors[.grab]!, x: x0)
                kinds[.grab] = renewed
            default:
                try expect(old.correlation(x0) >= OrientationHold.correlationThreshold, "\(variant.label) \(event): no rebase expected (kappa \(old.correlation(x0)))")
                return (0.0, nil)
            }
            if kinds.isEmpty { return (-before, nil) }
            return (testHoldEnergy(old, coefficients: Array(kinds.values), x: x0, target: oldTarget) - before, renewed)
        }
        var world = try World(bodies: [try variant.kernel()], configuration: WorldConfiguration(boundaryDrag: variant.drag, handRotation: lockedRotation))
        var anchors: [HandKind: HandAnchor] = [:]
        var rate = 0.0
        var lines: [String] = []
        var removals: [Double] = []
        var joinSwitch = 0.0
        var regrabChange = 0.0
        var maximumGap = 0.0
        var storedChecked = false
        var dragBooked = 0.0
        for (frame, event) in events.enumerated() {
            let heldBefore = anchors
            let pinnedBefore = world.hands.pinned[0]
            let x0 = world.bodies[0].kernel.state.positions
            let oldHold = world.hands.orientation[0]
            let oldTarget = world.hands.orientationTarget[0]
            let deltaBefore = oldHold.map { OrientationHold.wrappedDifference($0.z(x0), oldTarget) }
            let energyBefore = oldHold?.energy(x0, target: oldTarget) ?? 0.0
            let r = apply(event, to: &world, anchors: &anchors)
            if event == .wind || event == .stop { rate = r }
            let expected = try expectedSwitch(event, old: oldHold, oldTarget: oldTarget, x0: x0, anchors: anchors, pinned: pinnedBefore)
            if let renewed = expected.coefficients, event == .regrab || event == .grabJoin {
                let actual = world.hands.orientation[0]!.kindCoefficients[HandKind.grab.rawValue]!
                let worst = [abs(actual.stiffness - renewed.stiffness) / renewed.stiffness, abs(actual.damping - renewed.damping) / renewed.damping, abs(actual.torqueCap - renewed.torqueCap) / renewed.torqueCap, abs(actual.dampingCap - renewed.dampingCap) / renewed.dampingCap].max()!
                try expect(worst <= 1e-12, "\(variant.label) frame \(frame) \(event): grab coefficients \(actual) vs the new anchor's \(renewed)")
                if event == .regrab, let previous = oldHold?.kindCoefficients[HandKind.grab.rawValue] { regrabChange = abs(renewed.stiffness - previous.stiffness) / previous.stiffness }
            }
            let step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
            try expect(step.stopReason.isSuccess && step.segments.count == 1, "\(variant.label) frame \(frame) \(event): \(step.stopReason)")
            let segment = step.segments[0]
            dragBooked += segment.dragDissipation
            let x1 = world.bodies[0].kernel.state.positions
            if let drag = variant.drag, drag != .decision270 {
                // The drag row carries exactly the BFD, linear and D_w dissipation of the piece (independent evaluation) and
                // nothing of the hold, also with the D_w row (review M7).
                let kernel = world.bodies[0].kernel
                let masses = kernel.state.inverseMasses.map { 1.0 / $0 }
                let reference = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x1, beta: kernel.formDragBeta, lambda: 1.0, kappa: 0.02, vn: 0.003, vt: 0.003, h: segment.h, free: masses.map { _ in true })
                let increment = rotationIncrement(x0: x0, x: x1, masses: masses)
                var expectedDrag = drag.lowSpeedTerms.rotational * increment.inertia * increment.q * increment.q / segment.h
                for i in x0.indices { expectedDrag += Vec2.dot(reference.gradient[i], x1[i] - x0[i]) }
                try expect(abs(segment.dragDissipation - expectedDrag) <= 1e-9 * expectedDrag, "\(variant.label) frame \(frame) \(event): drag row \(segment.dragDissipation) vs BFD + linear + D_w \(expectedDrag)")
            }
            let booking = holdBooking(after: world, segment: segment, x0: x0, x1: x1, rate: rate, switched: expected.energy)
            // Anchor part: switch energies of the anchor events and the damping dissipation (targets never move).
            var anchorWork = 0.0, anchorDissipation = 0.0
            switch event {
            case .pin: anchorWork = -(heldBefore[.grab]!.energy(positions: x0))
            case .unpin: anchorWork = anchors[.grab]!.energy(positions: x0)
            case .endGrab: anchorWork = pinnedBefore ? 0.0 : -(heldBefore[.grab]!.energy(positions: x0))
            case .endMove: anchorWork = -(heldBefore[.move]!.energy(positions: x0))
            case .regrab: anchorWork = anchors[.grab]!.energy(positions: x0) - heldBefore[.grab]!.energy(positions: x0)
            case .grab, .move, .moveAlone, .grabJoin: anchorWork = 0.0
            default: break
            }
            for reading in segment.handReadings {
                let anchor = anchors[reading.kind]!
                anchorDissipation -= Vec2.dot(reading.damping, reading.anchor - anchor.anchor(positions: x0))
            }
            let expectedWork = anchorWork + booking.switched + booking.targetWork
            let expectedDissipation = anchorDissipation + booking.dissipation
            let workScale = abs(anchorWork) + abs(booking.switched) + abs(booking.targetWork) + 1e-15
            try expect(abs(segment.handWork - expectedWork) <= 1e-12 * workScale, "\(variant.label) frame \(frame) \(event): hand work \(segment.handWork) vs \(expectedWork) (switch \(booking.switched), target \(booking.targetWork), anchor \(anchorWork))")
            try expect(abs(segment.handDissipation - expectedDissipation) <= 1e-12 * (abs(anchorDissipation) + abs(booking.dissipation) + 1e-15), "\(variant.label) frame \(frame) \(event): dissipation \(segment.handDissipation) vs \(expectedDissipation)")
            switch event {
            case .grab, .unpin, .lock, .moveAlone:
                try expect(oldHold == nil && abs(booking.switched) <= 1e-20 && world.hands.orientation[0]!.locking.count == 1, "\(variant.label) frame \(frame) \(event): a new hold books 0: \(booking.switched)")
            case .pin, .allow:
                try expect(abs(booking.switched + energyBefore) <= 1e-12 * energyBefore && energyBefore >= 1e-4 && abs(deltaBefore ?? 0.0) >= 10.0 * Double.pi / 180.0,
                           "\(variant.label) frame \(frame) \(event): removal books -E_OH(x0) >= 1e-4 J at |delta| >= 10 deg: \(booking.switched), E \(energyBefore), delta \(String(describing: deltaBefore))")
                removals.append(energyBefore)
            case .endMove where frame < 20:
                try expect(abs(booking.switched + energyBefore) <= 1e-12 * energyBefore && energyBefore >= 1e-4 && abs(deltaBefore ?? 0.0) >= 10.0 * Double.pi / 180.0,
                           "\(variant.label) frame \(frame) \(event): removal books -E_OH(x0) >= 1e-4 J at |delta| >= 10 deg: \(booking.switched), E \(energyBefore), delta \(String(describing: deltaBefore))")
                removals.append(energyBefore)
            case .endMove:
                try expect(world.hands.orientation[0] == nil && abs(booking.switched + energyBefore) <= 1e-12 * max(energyBefore, 1e-18), "\(variant.label) frame \(frame): the last release removes the hold")
            case .move, .grabJoin, .endGrab:
                let hold = world.hands.orientation[0]!
                try expect(hold.locking.count == (event == .endGrab ? 1 : 2), "\(variant.label) frame \(frame): one hold shared by \(hold.locking)")
                try expect(event == .move || abs(booking.switched) >= 1e-9, "\(variant.label) frame \(frame) \(event): a joining or leaving input must change the hold energy: \(booking.switched)")
                if event == .grabJoin {
                    try expect(abs(booking.switched) >= 1e-6 && abs(deltaBefore ?? 0.0) >= 1.0 * Double.pi / 180.0, "\(variant.label) frame \(frame): the grab joining the move hold at delta \(String(describing: deltaBefore)) books \(booking.switched)")
                    joinSwitch = booking.switched
                }
            default: break
            }
            if rate == 0.0, booking.dissipation != 0.0 {
                maximumGap = max(maximumGap, booking.firstOrderGap / abs(booking.dissipation))
            }
            if !storedChecked, let hold = world.hands.orientation[0], hold.energy(x1, target: world.hands.orientationTarget[0]) >= 1e-6 {
                var without = world
                without.setHandRotation(.allowed)
                let stored = world.storedEnergy(positions: [x1]) - without.storedEnergy(positions: [x1])
                let expectedStored = hold.energy(x1, target: world.hands.orientationTarget[0])
                try expect(abs(stored - expectedStored) <= 1e-9 * expectedStored, "\(variant.label): stored E_OH \(stored) vs \(expectedStored)")
                storedChecked = true
            }
            lines.append("\(frame):\(event)[w=\(String(format: "%.3e", segment.handWork)),sw=\(String(format: "%.3e", booking.switched))]")
        }
        try expect(storedChecked && world.hands.orientation[0] == nil && world.hands.isIdle, "\(variant.label): after the release no hold and idle hands")
        try expect(variant.drag == .decision270 || dragBooked > 0.0, "\(variant.label): the drag variant must book drag: \(dragBooked)")
        // Ledger convergence over the same events with 8 and 16 substeps per frame; the OH work of the test's own switch
        // energies and the readings.
        func eventRun(substeps: Int) throws -> (residual: Double, withoutHold: Double, scale: Double) {
            var run = try World(bodies: [try variant.kernel()], configuration: WorldConfiguration(boundaryDrag: variant.drag, handRotation: lockedRotation))
            try expect(variant.label != "discRow" || run.bodies[0].kernel.rigidRotationDragUsesRow(h: frameDt / Double(substeps)), "discRow: the D_w row must be on at \(substeps) substeps")
            var held: [HandKind: HandAnchor] = [:]
            var currentRate = 0.0, holdWork = 0.0
            var frameIndex = 0
            var failure: Error?
            let result = try handLedgerRun(&run, frames: events.count, substeps: substeps, command: { w, _ in
                let x0 = w.bodies[0].kernel.state.positions
                let old = w.hands.orientation[0], oldTarget = w.hands.orientationTarget[0], pinned = w.hands.pinned[0]
                let event = events[frameIndex]
                let r = apply(event, to: &w, anchors: &held)
                if event == .wind || event == .stop { currentRate = r }
                do { holdWork += try expectedSwitch(event, old: old, oldTarget: oldTarget, x0: x0, anchors: held, pinned: pinned).energy } catch { failure = error }
                frameIndex += 1
            }, check: { segment in
                if let reading = segment.orientationReadings.first { holdWork += (reading.springTorque + reading.dampingTorque) * currentRate * segment.h }
            })
            if let failure { throw failure }
            return (result.residual, result.balance - (result.input - holdWork), result.scale)
        }
        let coarse = try eventRun(substeps: 8), fine = try eventRun(substeps: 16)
        let ratio = coarse.residual / fine.residual
        try expect(ratio >= 1.6 && ratio <= 2.4, "\(variant.label) OH ledger: residual must converge at first order: \(coarse.residual) \(fine.residual) ratio \(ratio)")
        try expect(abs(fine.withoutHold) >= 10.0 * abs(fine.residual), "\(variant.label) OH ledger: without the OH work the balance must not close: \(fine.withoutHold) vs residual \(fine.residual)")
        summary.append("\(variant.label)[removalsJ=\(removals.map { String(format: "%.3e", $0) }) joinSwitchJ=\(String(format: "%.3e", joinSwitch)) regrabDeltaK=\(String(format: "%.3e", regrabChange)) firstOrderGapRel=\(String(format: "%.3e", maximumGap)) drag=\(String(format: "%.3e", dragBooked))J residual8=\(coarse.residual) residual16=\(fine.residual) ratio=\(String(format: "%.3f", ratio)) withoutOH16=\(fine.withoutHold)]")
        if variant.label == "disc270" { summary.append(lines.joined(separator: " ")) }
    }
    // Review E3: a locked grab pressed again at another vertex of an elliptic disc takes the coefficients of the new anchor
    // (not the old ones) and books E(x0; new) - E(x0; old).
    let ellipse = circle(center: .zero, radius: 0.02, count: 24).map { Vec2(x: 1.4 * $0.x, y: 0.7 * $0.y) }
    let oval = try fanKernel(boundary: ellipse, center: .zero, mu: 60.0, mass: 2e-3, tau: 0.04)
    var regrab = try World(bodies: [oval], configuration: WorldConfiguration(boundaryDrag: .decision270, handRotation: lockedRotation))
    regrab.beginHand(.grab, handGrabAt(oval, vertex: 0), body: 0)
    regrab.setOrientationTargetRate(windRate, body: 0)
    _ = regrab.step(dt: frameDt, substeps: 1, gravity: .zero)
    regrab.setOrientationTargetRate(0.0, body: 0)
    let x0 = regrab.bodies[0].kernel.state.positions
    let old = regrab.hands.orientation[0]!, oldTarget = regrab.hands.orientationTarget[0]
    let oldGrab = regrab.hands.anchors[HandKind.grab.rawValue][0]!
    let second = handGrabAt(regrab.bodies[0].kernel, vertex: 6)
    regrab.beginHand(.grab, second, body: 0)
    let renewed = testCoefficients(old, kind: .grab, anchor: second, x: x0)
    let actual = regrab.hands.orientation[0]!.kindCoefficients[HandKind.grab.rawValue]!
    let previous = old.kindCoefficients[HandKind.grab.rawValue]!
    let segment = regrab.step(dt: frameDt, substeps: 1, gravity: .zero).segments[0]
    let switched = testHoldEnergy(old, coefficients: [renewed], x: x0, target: oldTarget) - old.energy(x0, target: oldTarget)
    let anchorSwitch = second.energy(positions: x0) - oldGrab.energy(positions: x0)
    let expectedWork = switched + anchorSwitch
    try expect(abs(actual.stiffness - renewed.stiffness) <= 1e-12 * renewed.stiffness && abs(actual.torqueCap - renewed.torqueCap) <= 1e-12 * renewed.torqueCap
               && abs(previous.stiffness - renewed.stiffness) >= 0.1 * renewed.stiffness && abs(switched) >= 1e-6 && abs(segment.handWork - expectedWork) <= 1e-12 * (abs(switched) + abs(anchorSwitch)),
               "regrab: coefficients \(actual) vs new anchor \(renewed) (old \(previous)), hand work \(segment.handWork) vs \(expectedWork)")
    print("BM19 " + summary.joined(separator: " ") + " regrab(k \(String(format: "%.5f", previous.stiffness))->\(String(format: "%.5f", actual.stiffness)),switchJ=\(String(format: "%.3e", switched)))")
}

private func testBM20AllowedBitwise() throws {
    // Both settings allowed (the default): a G8-like hand sequence equals the same sequence with setHandRotation(.allowed)
    // before every frame bitwise, and no hold is ever built. G1-G9 and W1-W51 against the P3-B logs are compared by the
    // math script.
    func run(touch: Bool) throws -> (hashes: [String], holds: Int) {
        var world = try World(bodies: [try handDisc(airDrag: 1e-2)], configuration: WorldConfiguration())
        var hashes: [String] = []
        var holds = 0
        for frame in 0..<14 {
            if touch { world.setHandRotation(.allowed) }
            let kernel = world.bodies[0].kernel
            switch frame {
            case 1: world.beginHand(.grab, handGrabAt(kernel, vertex: 3, target: kernel.state.positions[3] + Vec2(x: 2e-3, y: 0.0)), body: 0)
            case 3: world.beginHand(.move, HandAnchor.move(kernel: kernel, gravity: gStandard), body: 0)
            case 5: world.moveHand(.move, to: world.hands.anchors[HandKind.move.rawValue][0]!.target + Vec2(x: 0.0, y: 1e-3), body: 0)
            case 7: world.setPinned(true, body: 0)
            case 8: world.setPinned(false, body: 0)
            case 10: world.endHand(.grab, body: 0)
            case 12: world.endHand(.move, body: 0)
            default: break
            }
            let result = world.step(gravity: Vec2(x: 0.0, y: -gStandard))
            try expect(result.stopReason.isSuccess, "allowed run frame \(frame): \(result.stopReason)")
            holds += world.hands.orientation.compactMap { $0 }.count + result.segments.reduce(0) { $0 + $1.orientationReadings.count }
            hashes.append(stateHash(world) + " \(result.segments.map { "\($0.handWork.bitPattern),\($0.handDissipation.bitPattern)" })")
        }
        return (hashes, holds)
    }
    let plain = try run(touch: false), touched = try run(touch: true)
    try expect(plain.hashes == touched.hashes && plain.holds == 0 && touched.holds == 0, "allowed settings must build no hold and change nothing")
    print("BM20 frames=\(plain.hashes.count) holds=0 bitwise=true finalHash=\(plain.hashes.last!.prefix(16))")
}

private func testBM21DegenerateRebase() throws {
    // A disc released toward an elliptic rest shape (aspect 2) under a locked move whose target turns at 8 rad/s: kappa(x0)
    // falls below 0.98 and the hold rebases at that piece start with theta(x0) (not 0) and delta unchanged (1e-12), the
    // coefficients of the current configuration and the booked switch E_new(x0) - E_old(x0) (plus the target work of the
    // piece); the non-rigid share sqrt(1 - kappa^2) is registered; a trial with
    // |z(x)| < 0.5 |z(x0)| is infeasible (energy +infinity); every piece converges without NaN.
    let radius = 0.02
    let boundary = circle(center: .zero, radius: radius, count: 24)
    let rest = boundary.map { Vec2(x: 1.4 * $0.x, y: 0.7 * $0.y) } + [Vec2.zero]
    let body = try fanKernel(boundary: boundary, center: .zero, mu: 60.0, mass: 2e-3, tau: 0.04, rest: rest)
    var world = try World(bodies: [body], configuration: WorldConfiguration(boundaryDrag: .decision270, handRotation: lockedRotation))
    world.beginHand(.move, HandAnchor.move(kernel: body, gravity: gStandard), body: 0)
    // The target turns at 8 rad/s (test channel) so that theta(x0) is not 0 when the rebase happens.
    let rate = 8.0
    world.setOrientationTargetRate(rate, body: 0)
    var rebases = 0, firstRebase = -1
    var thetaAtRebase = 0.0
    var worstContinuity = 0.0, worstCoefficients = 0.0, worstSwitch = 0.0
    var maximumNonRigid = 0.0
    for frame in 0..<120 {
        let x0 = world.bodies[0].kernel.state.positions
        let old = world.hands.orientation[0]!
        let target = world.hands.orientationTarget[0]
        let step = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        try expect(step.stopReason.isSuccess && step.segments.allSatisfy { $0.stopReason == .converged }, "rebase fixture frame \(frame): \(step.stopReason)")
        let new = world.hands.orientation[0]!
        let kappa = old.correlation(x0)
        maximumNonRigid = max(maximumNonRigid, sqrt(max(0.0, 1.0 - kappa * kappa)))
        let x1 = world.bodies[0].kernel.state.positions
        try expect(x1.allSatisfy { $0.x.isFinite && $0.y.isFinite }, "frame \(frame): finite state")
        if new != old {
            try expect(kappa < OrientationHold.correlationThreshold && frame > 0, "frame \(frame): rebase only below the threshold: kappa \(kappa)")
            rebases += 1
            if firstRebase < 0 { firstRebase = frame; thetaAtRebase = old.angle(x0) }
            worstContinuity = max(worstContinuity, abs(wrapped(new.angle(x0) - old.angle(x0))), abs(OrientationHold.wrappedDifference(new.z(x0), target) - OrientationHold.wrappedDifference(old.z(x0), target)))
            let anchor = world.hands.anchors[HandKind.move.rawValue][0]!
            let expected = new.coefficients(for: .move, anchor: anchor, positions: x0)
            let actual = new.coefficients
            worstCoefficients = max(worstCoefficients, abs(actual.stiffness - expected.stiffness) / expected.stiffness, abs(actual.torqueCap - expected.torqueCap) / expected.torqueCap)
            let switched = new.energy(x0, target: target) - old.energy(x0, target: target)
            let reading = step.segments[0].orientationReadings[0]
            let targetWork = (reading.springTorque + reading.dampingTorque) * rate * step.segments[0].h
            try expect(abs(old.angle(x0)) >= 0.05, "frame \(frame): theta(x0) must be visibly non-zero at the rebase: \(old.angle(x0))")
            worstSwitch = max(worstSwitch, abs(step.segments[0].handWork - switched - targetWork) / max(abs(switched) + abs(targetWork), 1e-18))
            try expect(new.correlation(x0) >= 1.0 - 1e-12, "rebased hold must have kappa(x0) = 1: \(new.correlation(x0))")
        }
    }
    try expect(rebases >= 1 && worstContinuity <= 1e-12 && worstCoefficients <= 1e-12 && worstSwitch <= 1e-9, "rebases \(rebases), continuity \(worstContinuity), coefficients \(worstCoefficients), switch \(worstSwitch)")
    let hold = world.hands.orientation[0]!
    let x = world.bodies[0].kernel.state.positions
    let masses = x.indices.map { 1.0 / world.bodies[0].kernel.state.inverseMasses[$0] }
    let piece = OrientationPiece(startZ: hold.z(x), targetStep: 0.0, target: 0.0, h: bfdH)
    let collapsed = rigidlyMoved(x, masses: masses, alpha: 0.0, scale: 0.3, shift: .zero)
    let trial = hold.contribution(positions: collapsed, offset: 0, dofByParticle: identityDOFs(x.count), target: 0.0, piece: piece)
    try expect(trial.energy == .infinity, "collapsed trial must be infeasible: \(trial.energy)")
    print("BM21 rebases=\(rebases) firstRebaseFrame=\(firstRebase) thetaAtRebase=\(thetaAtRebase) continuity=\(worstContinuity) coefficients=\(worstCoefficients) switch=\(worstSwitch) maxNonRigid=\(maximumNonRigid) collapsedTrialInfeasible=true")
}

// MARK: Integration of the boundary drag with P3-A, P3-C1 and P3-D1: combination gates W68-W72

/// Rigid-body reading of a state over the free particles: mass, mass centroid, centroid velocity, polar inertia about the
/// centroid and the angular velocity of the least-squares rigid fit sum m r x v / sum m |r|^2.
private func rigidReading(_ state: ParticleState) -> (mass: Double, centroid: Vec2, velocity: Vec2, inertia: Double, omega: Double) {
    var mass = 0.0, c = Vec2.zero, v = Vec2.zero
    for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
        let m = 1.0 / state.inverseMasses[i]
        mass += m
        c += state.positions[i] * m
        v += state.velocities[i] * m
    }
    c = c / mass
    v = v / mass
    var inertia = 0.0, spin = 0.0
    for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
        let m = 1.0 / state.inverseMasses[i]
        let r = state.positions[i] - c
        inertia += m * r.lengthSquared
        spin += m * Vec2.cross(r, state.velocities[i] - v)
    }
    return (mass, c, v, inertia, spin / inertia)
}

/// Independent drag row of one body over a piece x0 -> x1 (the row the World books as `dragDissipation`): the decision 270
/// part, the BFD cubic and linear parts on the outer ring frozen at x0 (`bfdReference`, design 2.2 and A.1.2) and D_w on
/// the frame of x0 with the masses `inverseMasses` (addendum A.1.1: c0, I0 = sum m |x0 - c0|^2, g = m perp(r0) / I0,
/// q = sum g . (x1 - x0), D_w = rate I0 q^2 / (2 h), rate = phi_f k_w while beta > 0), each as grad D(x1; x0) . (x1 - x0).
/// Returns the row, its D_w part, the D_w net force, the net drag force -Sum grad D with the scale Sum |grad D|, and the
/// per-particle drag gradient grad D(x1; x0).
private func independentDragRow(_ kernel: Kernel, x0: [Vec2], x1: [Vec2], inverseMasses: [Double], h: Double)
    -> (row: Double, rotation: Double, rotationForce: Vec2, force: Vec2, scale: Double, gradient: [Vec2]) {
    let free = inverseMasses.map { $0 > 0.0 }
    let p = kernel.parameters
    var gradient = Array(repeating: Vec2.zero, count: x0.count)
    for i in x0.indices where free[i] {
        gradient[i] += QuadraticAirDrag.evaluate(displacement: x1[i] - x0[i], coefficient: kernel.airDragCoefficients[i], h: h).gradient
    }
    if kernel.formDragBeta > 0.0 {
        let bfd = bfdReference(ring: kernel.formDragOuterRing, x0: x0, x: x1, beta: kernel.formDragBeta, lambda: p.leewardFraction, kappa: p.tangentialRatio,
                               vn: p.viscousNormalSpeed, vt: p.viscousTangentialSpeed, h: h, free: free)
        for i in x0.indices { gradient[i] += bfd.gradient[i] }
    }
    var rotation = 0.0
    var rotationForce = Vec2.zero
    let rate = kernel.formDragBeta > 0.0 ? p.formDragShare * p.rotationalDampingRate : 0.0
    if rate > 0.0 {
        var mass = 0.0, c = Vec2.zero
        for i in x0.indices where free[i] { mass += 1.0 / inverseMasses[i]; c += x0[i] / inverseMasses[i] }
        c = c / mass
        var inertia = 0.0
        for i in x0.indices where free[i] { inertia += (x0[i] - c).lengthSquared / inverseMasses[i] }
        var q = 0.0
        var g = Array(repeating: Vec2.zero, count: x0.count)
        for i in x0.indices where free[i] {
            let r = x0[i] - c
            g[i] = Vec2(x: -r.y, y: r.x) * (1.0 / (inverseMasses[i] * inertia))
            q += Vec2.dot(g[i], x1[i] - x0[i])
        }
        let coefficient = rate * inertia / h
        rotation = coefficient * q * q
        for i in x0.indices where free[i] {
            gradient[i] += g[i] * (coefficient * q)
            rotationForce = rotationForce - g[i] * (coefficient * q)
        }
    }
    var row = 0.0, force = Vec2.zero, scale = 0.0
    for i in x0.indices where free[i] {
        row += Vec2.dot(gradient[i], x1[i] - x0[i])
        force = force - gradient[i]
        scale += gradient[i].length
    }
    return (row, rotation, rotationForce, force, scale, gradient)
}

/// Round of the P3-D1 gas fixture (1.x standard inertial mass, 270 drag C) resting on the ground at y = 0 after 0.5 s under
/// gravity with default friction and phi_f = 0 (60 frames, 2 substeps), velocities left as they are.
private func restingRound(_ f: GasFixture) throws -> Kernel {
    var kernel = try gasKernel(f, frame: .normal, velocities: nil, drag: true)
    kernel = translated(kernel, by: Vec2(x: 0.0, y: 0.5 * hContact - kernel.state.positions.map(\.y).min()!))
    var configuration = withFriction()
    configuration.ground = Ground(y: 0.0)
    var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [f.ratio])
    for frame in 0..<60 {
        let r = world.step(dt: frameDt, substeps: 2, gravity: gasGravity)
        try expect(r.stopReason.isSuccess, "settling frame \(frame): \(r.stopReason)")
    }
    return world.bodies[0].kernel
}

private func testW68BoundaryDragWithFriction() throws {
    // BFD with A (addendum A.1.5 rolling resistance): the round rests on the ground (restingRound), then starts rolling
    // without slip at 0.3 and 1 m/s (v = V + omega perp(r), omega = -V / R with R the centroid height), or sliding at 1 m/s
    // without spin; gravity, default friction (window and ground mu 0.375), 1 s (120 frames, 2 substeps; a 0.5 s window
    // left the 0.3 m/s roll in its start transient). Three drag settings: phi_f = 0 (decision 270 with friction only, the
    // reference), the BFD without the low-speed terms, and the World default (BFD, linear terms, D_w). Registered: the
    // decay rate -ln(v(T)/V)/T of the centroid speed and its excess over the reference. Required: the ball rolls at the end
    // (rolling starts: |omega| R / v in [0.8, 1.2] for all three settings; slide start: the default's |omega| R / v at
    // least 0.8 times that of phi_f = 0) and the default's end speed is at least 80% of the phi_f = 0 end speed; the
    // default's excess decay over the reference is at most k_w = 0.6/s (D_w dissipates at most 2 k_w KE_rot <= 2 k_w KE, so
    // it cannot slow the speed faster than k_w, and the BFD and linear terms replace the decision 270 drag of the same
    // total); the D_w and linear share (default minus BFD without low-speed terms) lies within [0.5, 1.5] of the rigid
    // rolling estimate k_w I / (I + M R^2) (plus 0.05/s for the linear terms).
    let f = try gasFixture()
    let rest = try restingRound(f)
    let reading = rigidReading(rest.state)
    let radius = reading.centroid.y
    let duration = 1.0
    let rolling = BoundaryDragConfiguration.defaultRotationalDampingRate * reading.inertia / (reading.inertia + reading.mass * radius * radius)
    func run(_ drag: BoundaryDragConfiguration, speed: Double, roll: Bool) throws -> (decay: Double, ratio: Double, end: Double, travel: Double) {
        var kernel = rest
        let c = reading.centroid
        let omega = roll ? -speed / radius : 0.0
        kernel.state.velocities = kernel.state.positions.map { x in let r = x - c; return Vec2(x: speed, y: 0.0) + Vec2(x: -r.y, y: r.x) * omega }
        var configuration = withFriction(WorldConfiguration(boundaryDrag: drag))
        configuration.ground = Ground(y: 0.0)
        var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [f.ratio])
        for frame in 0..<Int((duration / frameDt).rounded()) {
            let r = world.step(dt: frameDt, substeps: 2, gravity: gasGravity)
            try expect(r.stopReason.isSuccess, "\(drag.formDragShare) \(speed) frame \(frame): \(r.stopReason)")
        }
        let end = rigidReading(world.bodies[0].kernel.state)
        return (-log(end.velocity.x / speed) / duration, abs(end.omega) * end.centroid.y / end.velocity.x, end.velocity.x, end.centroid.x - c.x)
    }
    var rows: [String] = []
    var checks: [(String, Double, Double)] = []
    var rolls: [(String, Bool, [Double], Double)] = []
    for (speed, roll) in [(0.3, true), (1.0, true), (1.0, false)] {
        let reference = try run(.decision270, speed: speed, roll: roll)
        let cubic = try run(cubicDrag(), speed: speed, roll: roll)
        let standard = try run(.standard, speed: speed, roll: roll)
        let name = "\(roll ? "roll" : "slide")\(speed)"
        rolls.append((name, roll, [reference, cubic, standard].map(\.ratio), standard.end / reference.end))
        let excess = standard.decay - reference.decay
        let lowSpeed = standard.decay - cubic.decay
        checks.append((name, excess, lowSpeed))
        rows.append("\(name): decay270=\(reference.decay) decayCubic=\(cubic.decay) decayDefault=\(standard.decay) excess=\(excess) lowSpeedShare=\(lowSpeed) rollRatio=\(standard.ratio) vEnd=\(standard.end) travel=\(standard.travel) travel270=\(reference.travel)")
    }
    for (name, roll, ratios, kept) in rolls {
        let rolled = roll ? ratios.allSatisfy { $0 >= 0.8 && $0 <= 1.2 } : ratios[2] >= 0.8 * ratios[0]
        try expect(rolled && kept >= 0.8,
                   "\(name): the ball must still roll (omega R / v \(ratios)) and keep 80% of the reference speed (\(kept)) (\(rows))")
    }
    for (name, excess, lowSpeed) in checks {
        try expect(excess <= BoundaryDragConfiguration.defaultRotationalDampingRate,
                   "\(name): the default decays faster than friction with the 270 drag by \(excess)/s > k_w (\(rows))")
        try expect(lowSpeed >= 0.5 * rolling && lowSpeed <= 1.5 * rolling + 0.05,
                   "\(name): the D_w and linear share \(lowSpeed)/s must lie within 0.5 and 1.5 times the rolling estimate \(rolling)/s (plus 0.05/s for the linear terms) (\(rows))")
    }
    print("W68 R=\(radius) I/(I+MR^2)=\(reading.inertia / (reading.inertia + reading.mass * radius * radius)) rollingEstimate=\(rolling) | " + rows.joined(separator: " | "))
}

private func testW69BoundaryDragWithGasMass() throws {
    // BFD with D1: D_w freezes its frame at the piece start after the variable-mass update, so I(x0) and g carry the masses
    // of the piece. A round on the mole path (zero gravity, World default drag) moves at 0.5 m/s and spins at 4 rad/s and
    // gets toMax; 1 substep, 72 pieces. (a) The drag row of every piece equals the independent row with the updated masses
    // (1e-9 relative); with the pre-update masses it would differ by more than 1e3 times that on the pieces where the
    // mass changes. (b) The momentum after the piece minus the momentum after the piece-start update equals h times the net
    // drag force at x1 (internal forces sum to 0; D_w adds no net force) to 1e-8 relative to h Sum |grad D|; and the torque
    // balance of the Newton objective about the x0 centroid c: Sum (x1 - c) x (G_c + grad D) = 0 to 1e-3 relative to
    // Sum |x1 - c| |grad D|, where G_c is the World's own assembly without drag (includeDrag: false: inertia toward the
    // target y of the updated masses and velocities, material with its relaxation rows frozen at x0, area, self-contact)
    // at x1 from x0, and grad D the independent drag gradient with the updated masses. (a) recomputes the row at the
    // solver's own x1, so it checks the ledger only; this balance is what checks that the Newton objective carries D_w with
    // the updated masses (a solver on stale masses brakes the spin by I0_old / I0 of k_w). G_c is needed because the
    // relaxation rows linearized at x0 are not exactly rotation invariant over a finite step, so the plain angular
    // momentum change is not the drag torque alone; the Newton tolerance leaves about 1e-5 of the scale. (c) The one
    // ledger closes over 8, 16 and 32 substeps (frames 1 to 12 with toMax, 1 m/s as in W67 and spin 2 rad/s: at 4 rad/s the residual of the
    // gas input is not yet monotone at 8 substeps, with phi_f = 0 as well), first order, with gasInputWork and
    // massAccretionLoss above ten times the residual; dragDissipation is registered (the residual is the numerical error
    // of the 0.16 J gas input, so a D_w error hides in it, which is why (a) checks the drag row piece by piece).
    let f = try gasFixture()
    func start(speed: Double, spin: Double) throws -> World {
        var kernel = try gasKernel(f, frame: .normal, velocities: nil, drag: true)
        kernel.state.velocities = gasSwirl(kernel.state.positions, translation: Vec2(x: speed, y: 0.0), spin: spin, radial: 0.0)
        var world = try World(bodies: [kernel], configuration: WorldConfiguration(), weightRatios: [f.ratio])
        world.setGasSettings(WorldGasSettings())
        world.registerGas(body: 0, registration: f.registration, molePath: true)
        return world
    }
    var world = try start(speed: 0.5, spin: 4.0)
    world.gasRamp(body: 0, to: .maximum)
    var worstRow = 0.0, worstMomentum = 0.0, worstNet = 0.0, staleDifference = 0.0, largestSeparation = 0.0, worstTorque = 0.0
    var massPieces = 0, rotationShare = 0.0, rowSum = 0.0
    var massRange = (Double.infinity, 0.0)
    for piece in 0..<72 {
        var probe = world
        _ = probe.applyGasMassUpdate()
        let x0 = world.bodies[0].kernel.state.positions
        let before = world.bodies[0].kernel.state.inverseMasses
        let updated = probe.bodies[0].kernel.state.inverseMasses
        let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.count == 1, "piece \(piece): \(r.stopReason)")
        let kernel = world.bodies[0].kernel
        try expect(kernel.state.inverseMasses == updated, "piece \(piece): the committed masses must be those of the piece-start update")
        let x1 = kernel.state.positions
        let independent = independentDragRow(kernel, x0: x0, x1: x1, inverseMasses: updated, h: hSegment)
        let row = r.segments[0].dragDissipation
        worstRow = max(worstRow, abs(row - independent.row) / abs(independent.row))
        if before != updated {
            massPieces += 1
            let stale = independentDragRow(kernel, x0: x0, x1: x1, inverseMasses: before, h: hSegment)
            staleDifference += abs(stale.row - independent.row)
            largestSeparation = max(largestSeparation, abs(stale.row - independent.row) / abs(independent.row))
        }
        let impulse = momentumNow(world) - momentumNow(probe)
        worstMomentum = max(worstMomentum, (impulse - independent.force * hSegment).length / (hSegment * independent.scale))
        worstNet = max(worstNet, independent.rotationForce.length / independent.scale)
        let layout = world.makeLayout(bodyIndices: [0])
        let target = probe.bodies[0].kernel.globalInertialTarget(h: hSegment, gravity: .zero)
        let conservative = world.assemble(
            layout: layout, positions: world.islandPositions(layout: layout, bodyPositions: [x1]), substepStart: [x0],
            inertialTarget: [target], h: hSegment, includeDrag: false
        ).system.gradient
        let dofs = layout.bodyDOFMaps[0]
        var centroid = Vec2.zero, total = 0.0
        for i in x0.indices where updated[i] > 0.0 { centroid += x0[i] / updated[i]; total += 1.0 / updated[i] }
        centroid = centroid / total
        var torque = 0.0, torqueScale = 0.0
        for i in x0.indices where dofs[i] >= 0 {
            let r = x1[i] - centroid
            torque += Vec2.cross(r, Vec2(x: conservative[dofs[i]], y: conservative[dofs[i] + 1]) + independent.gradient[i])
            torqueScale += r.length * independent.gradient[i].length
        }
        worstTorque = max(worstTorque, abs(torque) / torqueScale)
        rotationShare += independent.rotation
        rowSum += independent.row
        let mass = HandAnchor.inertialMass(kernel)
        massRange = (min(massRange.0, mass), max(massRange.1, mass))
    }
    try expect(massPieces >= 60 && massRange.1 >= 1.2 * massRange.0 && rotationShare >= 0.1 * rowSum,
               "the fixture must grow the mass while D_w matters: \(massPieces) pieces, mass \(massRange), D_w share \(rotationShare / rowSum)")
    let separation = staleDifference / rowSum
    try expect(worstRow <= 1e-9 && separation >= 1e3 * 1e-9,
               "(a) the drag row must use the updated masses: worst \(worstRow), pre-update rows off by \(separation) of the drag (largest piece \(largestSeparation))")
    try expect(worstMomentum <= 1e-8 && worstNet <= 1e-12, "(b) momentum after the mass update must change by h F_drag(x1): worst \(worstMomentum), D_w net force \(worstNet)")
    try expect(worstTorque <= 1e-3, "(b) the Newton objective must carry the drag torque with the updated masses: worst torque residual \(worstTorque) of Sum |x1 - c| |grad D|")
    func ledger(substeps: Int) throws -> UnifiedLedger {
        var w = try start(speed: 1.0, spin: 2.0)
        _ = w.step(dt: frameDt, substeps: substeps, gravity: .zero)
        return try unifiedLedgerRun(&w, frames: 1...12, substeps: substeps) { w, frame in
            if frame == 1 { w.gasRamp(body: 0, to: .maximum) }
        }
    }
    let runs = try [8, 16, 32].map { try ledger(substeps: $0) }
    let closure = try expectUnifiedClosure("toMax", runs, matter: ["gasInputWork", "massAccretionLoss"]) + " dragDissipation=\(runs[2].rows["dragDissipation"]!)"
    print("W69 massPieces=\(massPieces) inertialMass=\(massRange.0)...\(massRange.1) DwShare=\(rotationShare / rowSum) worstRowRel=\(worstRow) preUpdateRowsOff=\(separation) preUpdateLargestPiece=\(largestSeparation) worstMomentumRel=\(worstMomentum) DwNetForceRel=\(worstNet) worstTorqueResidualRel=\(worstTorque) | \(closure)")
}

private func testW70BoundaryDragWithLayers() throws {
    // BFD with C-a: the drag is a per-body dissipation, so excluded and deferred pairs do not change it. Discs with air drag
    // C = 1e-2 (World default: BFD, linear terms, D_w), zero gravity. (a) A (back) spins at 5 rad/s and passes at 0.3 m/s
    // through B (normal) that it overlaps by 200 mm^2: 24 pieces, both discs bitwise the discs alone, and the drag row the sum
    // of the single-disc rows (1e-14 relative). (b) The C9 sequence of W63(b) (the discs meet at 0.2 m/s each, A spinning
    // at 15 rad/s, A to front, normal, back, normal) in pieces of 1/960 s: on every piece, excluded, deferred (E_sep on) or
    // admitted, the drag row equals the independent sum of both discs (1e-9). (c) The W67(a) closure with the World default
    // drag: 8, 16 and 32 substeps, first order, separationAdmission, separationRelease and dragDissipation above ten times
    // the residual.
    func spun(_ kernel: Kernel, spin: Double) -> Kernel {
        var k = kernel
        let c = rigidReading(k.state).centroid
        k.state.velocities = zip(k.state.positions, k.state.velocities).map { x, v in let r = x - c; return v + Vec2(x: -r.y, y: r.x) * spin }
        return k
    }
    let a = spun(try layerDisc(center: .zero, velocity: Vec2(x: 0.3, y: 0.0), airDrag: 1e-2), spin: 5.0)
    let offset = overlapOffset(200e-6, a: a, b: a, range: 0.04)
    let b = translated(try layerDisc(center: .zero, airDrag: 1e-2), by: Vec2(x: offset, y: 0.0))
    var pair = try World(bodies: [a, b], configuration: withFriction(WorldConfiguration()), layers: [.back, .normal])
    var aloneA = try World(bodies: [a], configuration: withFriction(WorldConfiguration()))
    var aloneB = try World(bodies: [b], configuration: withFriction(WorldConfiguration()))
    var worstSum = 0.0, dragA = 0.0
    for piece in 0..<24 {
        let r = pair.step(dt: hSegment, substeps: 1, gravity: .zero)
        let p = aloneA.step(dt: hSegment, substeps: 1, gravity: .zero), q = aloneB.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && p.stopReason.isSuccess && q.stopReason.isSuccess, "(a) piece \(piece)")
        try expect(sameState(pair, 0, aloneA, 0) && sameState(pair, 1, aloneB, 0), "(a) piece \(piece): excluded discs must move bitwise as alone")
        let single = p.segments[0].dragDissipation + q.segments[0].dragDissipation
        worstSum = max(worstSum, abs(r.segments[0].dragDissipation - single) / abs(single))
        dragA += p.segments[0].dragDissipation
    }
    try expect(worstSum <= 1e-14 && dragA > 0.0 && overlapArea(pair, 0, 1) > 0.0, "(a) the drag row must be the sum of the single-disc rows: \(worstSum)")
    func sweepWorld() throws -> World {
        try World(bodies: [
            spun(try layerDisc(center: Vec2(x: -0.0205, y: 0.0), velocity: Vec2(x: 0.2, y: 0.0), airDrag: 1e-2), spin: 15.0),
            try layerDisc(center: Vec2(x: 0.0205, y: 0.0), velocity: Vec2(x: -0.2, y: 0.0), airDrag: 1e-2),
        ], configuration: withFriction(WorldConfiguration()))
    }
    var sweep = try sweepWorld()
    let commands: [Int: WorldLayer] = [2: .front, 8: .normal, 11: .back, 13: .normal]
    var worstRow = 0.0
    var counts: [WorldPairState: Int] = [:]
    var separationPieces = 0
    for piece in 0..<(72 * 8) {
        if piece % 8 == 0, let layer = commands[piece / 8] { sweep.setLayer(layer, body: 0) }
        let x0 = sweep.bodies.map(\.kernel.state.positions)
        let r = sweep.step(dt: frameDt / 8.0, substeps: 1, gravity: .zero)
        try expect(r.stopReason.isSuccess && r.segments.count == 1, "(b) piece \(piece): \(r.stopReason)")
        var independent = 0.0
        for k in sweep.bodies.indices {
            let kernel = sweep.bodies[k].kernel
            independent += independentDragRow(kernel, x0: x0[k], x1: kernel.state.positions, inverseMasses: kernel.state.inverseMasses, h: frameDt / 8.0).row
        }
        worstRow = max(worstRow, abs(r.segments[0].dragDissipation - independent) / abs(independent))
        counts[sweep.pairState(0, 1), default: 0] += 1
        if r.segments[0].separationEnergy > 0.0 { separationPieces += 1 }
    }
    try expect(worstRow <= 1e-9 && counts[.deferred, default: 0] >= 16 && counts[.excluded, default: 0] > 0 && counts[.admitted, default: 0] > 0 && separationPieces > 0,
               "(b) the drag row must equal the independent rows in every pair state: worst \(worstRow), states \(counts), E_sep pieces \(separationPieces)")
    func layerRun(substeps: Int) throws -> UnifiedLedger {
        var world = try sweepWorld()
        let first = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(first.stopReason.isSuccess, "(c) frame 1: \(first.stopReason)")
        return try unifiedLedgerRun(&world, frames: 2...72, substeps: substeps) { world, frame in
            if let layer = commands[frame] { world.setLayer(layer, body: 0) }
        }
    }
    let closure = try expectUnifiedClosure("layers", try [8, 16, 32].map { try layerRun(substeps: $0) }, matter: ["separationAdmission", "separationRelease", "dragDissipation"])
    print("W70 excluded: bitwise24=true worstSumRel=\(worstSum) dragA=\(dragA) | sweep: worstRowRel=\(worstRow) excluded=\(counts[.excluded, default: 0]) deferred=\(counts[.deferred, default: 0]) admitted=\(counts[.admitted, default: 0]) EsepPieces=\(separationPieces) | \(closure)")
}

/// `unifiedLedgerRun` without gravity that hands every committed piece to `inspect` (in order).
private func unifiedLedgerInspecting(_ world: inout World, frames: ClosedRange<Int>, substeps: Int, command: (inout World, Int) -> Void,
                                     inspect: (WorldSegmentDiagnostic) -> Void) throws -> UnifiedLedger {
    let kinetic0 = kineticEnergy(world)
    let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    var dissipation = 0.0, input = 0.0
    var rows: [String: Double] = [:]
    for frame in frames {
        command(&world, frame)
        let step = world.step(dt: frameDt, substeps: substeps, gravity: .zero)
        try expect(step.stopReason.isSuccess, "ledger substeps \(substeps) frame \(frame): \(step.stopReason)")
        for segment in step.segments {
            dissipation += segment.ledgerDissipation
            input += segment.ledgerInput
            for (name, value) in unifiedLedgerRows(segment) { rows[name, default: 0.0] += value }
            inspect(segment)
        }
    }
    let residual = kineticEnergy(world) - kinetic0 + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0 + dissipation - input
    return (residual, rows, 0)
}

private func testW71OrientationHoldWithFrictionAndHands() throws {
    // Addendum A.2 with A and B: the W64 fixture (disc r 20 mm, zero gravity, drag 1e-2 with the World default BFD, on a
    // window moving at (0.05, 0.01) m/s, default friction; frame 1 a grab at the top vertex, or a move anchor, pulls it
    // 10 mm into the window and then drags it the other way at 0.1 m/s) with that input's rotation setting off and the disc
    // spinning at 5 rad/s when the hand takes it, so the orientation hold stops the spin while the hand, the friction and
    // the drag act; frame 8 switches the setting back on (the hold is removed, booking -E_OH(x0)). Frames 1 to 12 at 8, 16
    // and 32 substeps: the residual shrinks at first order; handWork, handDissipation, frictionDissipation,
    // frictionInputWork and externalWork and the hold's own damping dissipation (from the readings, -tau_damp times the
    // turn of the piece) each exceed ten times it, the removal energy E_OH(x0) five times. dragDissipation (about 1e-5 J,
    // of the order of the residual that the stiff hand spring sets) is registered; the drag row itself is checked piece by
    // piece in W69 and W70.
    var summary: [String] = []
    let spin = 5.0, removalFrame = 8, rise = 0.01, press = 0.01, dragSpeed = 0.1
    for kind in HandKind.allCases {
        let locked = kind == .grab ? HandRotationSettings(allowRotationWhileMoving: true, allowSpinWhileGrabbed: false)
            : HandRotationSettings(allowRotationWhileMoving: false, allowSpinWhileGrabbed: true)
        func run(substeps: Int) throws -> (ledger: UnifiedLedger, removal: Double, holdDamping: Double, holdPieces: Int) {
            let rest = WindowRectangle(left: -0.2, right: 0.2, bottom: -0.02, top: 0.0)
            let moved = WindowRectangle(left: rest.left + 0.05, right: rest.right + 0.05, bottom: rest.bottom + rise, top: rest.top + rise)
            var configuration = withFriction(WorldConfiguration(handRotation: locked))
            configuration.windows = [KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.0, rectangle: rest), WindowKeyframe(time: 1.0, rectangle: moved)])]
            var body = try handDisc(center: Vec2(x: 0.0, y: 0.02 + 0.5 * hContact), airDrag: 1e-2)
            let c = rigidReading(body.state).centroid
            body.state.velocities = body.state.positions.map { x in Vec2(x: -(x - c).y, y: (x - c).x) * spin }
            var world = try World(bodies: [body], configuration: configuration)
            var anchor = kind == .grab ? handGrabAt(body, vertex: 6) : HandAnchor.move(kernel: body, gravity: gStandard)
            let start = anchor.target
            anchor.target = start - Vec2(x: 0.0, y: press)
            var removal = 0.0, holdDamping = 0.0, holdPieces = 0
            var angle = 0.0
            let ledger = try unifiedLedgerInspecting(&world, frames: 1...12, substeps: substeps, command: { world, frame in
                if frame == 1 { world.beginHand(kind, anchor, body: 0) } else {
                    world.moveHand(kind, to: anchor.target - Vec2(x: dragSpeed * Double(frame - 1) * frameDt, y: 0.0), body: 0)
                }
                if frame == removalFrame, let hold = world.hands.orientation[0] {
                    removal = hold.energy(world.bodies[0].kernel.state.positions, target: world.hands.orientationTarget[0])
                    world.setHandRotation(.allowed)
                }
            }, inspect: { segment in
                guard let reading = segment.orientationReadings.first else { return }
                holdDamping -= reading.dampingTorque * (reading.angle - angle)
                angle = reading.angle
                holdPieces += 1
            })
            return (ledger, removal, holdDamping, holdPieces)
        }
        let runs = try [8, 16, 32].map { try run(substeps: $0) }
        let fine = runs[2]
        try expect(fine.holdPieces == (removalFrame - 1) * 32 && runs.allSatisfy { $0.removal > 0.0 }, "\(kind): the hold must act until the removal frame and be removed with E_OH > 0: \(fine.holdPieces) pieces, removal \(runs.map(\.removal))")
        try expect(abs(fine.removal) >= 5.0 * abs(fine.ledger.residual) && abs(fine.holdDamping) >= 10.0 * abs(fine.ledger.residual),
                   "\(kind): the hold's removal energy \(fine.removal) must exceed five and its damping \(fine.holdDamping) ten times the residual \(fine.ledger.residual)")
        summary.append(try expectUnifiedClosure("\(kind)", runs.map(\.ledger), matter: ["handWork", "handDissipation", "frictionDissipation", "frictionInputWork", "externalWork"])
            + " removalEOH=\(fine.removal) holdDamping=\(fine.holdDamping) dragDissipation=\(fine.ledger.rows["dragDissipation"]!) holdPieces=\(fine.holdPieces)")
    }
    print("W71 " + summary.joined(separator: " | "))
}

private func testW72PieceStartOrderWithBoundaryDrag() throws {
    // The W66 order gate with the boundary drag commands: the W66 round gas body (1.3 n_std, open nozzle, 0.05 m/s) and the
    // disc 0.5 h to its right in the back layer, World default drag with C on both, default friction, zero gravity. In one
    // frame: the disc returns to the normal layer, the round gets toMax, both rotation settings go off, a grab takes the
    // round's top vertex, a move takes the disc and the round's boundary drag changes to phi_f = 0.5. Three command orders
    // commit bitwise the same states and ledger rows for 12 pieces, and every command acts on the first piece: the pair is
    // admitted, both bodies carry an orientation hold, the round's D_w rate is phi_f k_w = 0.3/s and its drag row that of
    // phi_f = 0.5.
    let f = try gasFixture()
    var round = try gasKernel(f, frame: .normal, velocities: nil, drag: true)
    round.state.velocities = round.state.velocities.map { _ in Vec2(x: 0.0, y: 0.05) }
    let right = round.state.positions.max { $0.x < $1.x }!
    let disc = try layerDisc(center: Vec2(x: right.x + 0.02 + 0.5 * hContact, y: right.y), airDrag: 1e-2)
    let top = round.state.positions.indices.max { round.state.positions[$0].y < round.state.positions[$1].y }!
    let half = BoundaryDragConfiguration(formDragShare: 0.5)
    // Known slow-tail fixture like W66 (design docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 5.2): the first piece
    // converges in 47 outer iterations and must not split. Unlike W66 the gate keeps the default cap: W72 is the gate that
    // took the default to C = 64 (orchestrator's ruling 16; at C = 32 its first piece exhausts the cap at h, h/2 and h/4),
    // so a smaller default turns it red (red control RN6).
    func world() throws -> World {
        let configuration = withFriction(WorldConfiguration())
        var w = try World(bodies: [round, disc], configuration: configuration, weightRatios: [f.ratio, 1.0], layers: [.normal, .back])
        w.setGasSettings(WorldGasSettings())
        w.registerGas(body: 0, registration: f.registration, tied: false, standardRatio: 1.3)
        return w
    }
    let commands: [(inout World) throws -> Void] = [
        { $0.setLayer(.normal, body: 1) },
        { $0.gasRamp(body: 0, to: .maximum) },
        { $0.setHandRotation(HandRotationSettings(allowRotationWhileMoving: false, allowSpinWhileGrabbed: false)) },
        { $0.beginHand(.grab, handGrabAt(round, vertex: top), body: 0) },
        { $0.beginHand(.move, HandAnchor.move(kernel: disc, gravity: gStandard), body: 1) },
        { try $0.setBoundaryDrag(half, body: 0) },
    ]
    let orders = [[0, 1, 2, 3, 4, 5], [5, 4, 3, 2, 1, 0], [3, 0, 5, 2, 4, 1]]
    var worlds = try orders.map { order -> World in
        var w = try world()
        for index in order { try commands[index](&w) }
        return w
    }
    var reference = try world()
    for index in 0..<5 { try commands[index](&reference) }
    var firstRow = ""
    for piece in 0..<12 {
        let x0 = worlds[0].bodies.map(\.kernel.state.positions)
        let results = worlds.indices.map { worlds[$0].step(dt: hSegment, substeps: 1, gravity: .zero) }
        try expect(results.allSatisfy { $0.stopReason.isSuccess && $0.segments.count == 1 }, "piece \(piece): \(results.map(\.stopReason))")
        let s = results[0].segments[0]
        for k in 1..<worlds.count {
            let t = results[k].segments[0]
            try expect(stateHash(worlds[0]) == stateHash(worlds[k]) && s.pairTransitions == t.pairTransitions && s.frictionFrames == t.frictionFrames
                       && s.ledgerInput.bitPattern == t.ledgerInput.bitPattern && s.ledgerDissipation.bitPattern == t.ledgerDissipation.bitPattern
                       && s.dragDissipation.bitPattern == t.dragDissipation.bitPattern && s.handWork.bitPattern == t.handWork.bitPattern,
                       "piece \(piece): order \(orders[k]) must commit bitwise the order \(orders[0])")
        }
        let q = reference.step(dt: hSegment, substeps: 1, gravity: .zero)
        if piece == 0 {
            let kernel = worlds[0].bodies[0].kernel
            var independent = 0.0
            for k in worlds[0].bodies.indices {
                let body = worlds[0].bodies[k].kernel
                independent += independentDragRow(body, x0: x0[k], x1: body.state.positions, inverseMasses: body.state.inverseMasses, h: hSegment).row
            }
            try expect(s.pairTransitions.contains { $0.to == .admitted } && s.orientationReadings.count == 2 && worlds[0].gas.events.contains { $0.kind == .autoTie },
                       "the first piece must admit the pair, hold both bodies and tie the nozzle: \(s.pairTransitions) \(s.orientationReadings.count)")
            try expect(kernel.parameters.formDragShare == 0.5 && kernel.rigidRotationDragRate == 0.5 * BoundaryDragConfiguration.defaultRotationalDampingRate
                       && worlds[0].bodies[1].kernel.parameters.formDragShare == 1.0,
                       "setBoundaryDrag must change only the round: \(kernel.parameters.formDragShare) \(kernel.rigidRotationDragRate)")
            let drift = abs(s.dragDissipation - independent) / abs(independent)
            let change = abs(s.dragDissipation - q.segments[0].dragDissipation) / abs(independent)
            try expect(drift <= 1e-9 && change > 1e-3, "the first piece's drag row must be that of phi_f = 0.5: \(drift), change against phi_f = 1: \(change)")
            firstRow = "cap=\(worlds[0].configuration.outerIterationCap) maxOuter=\(s.maximumOuterIterations) transitions=\(s.pairTransitions.map { "\($0.from)->\($0.to)" }) holds=\(s.orientationReadings.count) DwRate=\(kernel.rigidRotationDragRate) dragRow=\(s.dragDissipation) dragRowPhi1=\(q.segments[0].dragDissipation) dragRowRel=\(drift)"
        }
    }
    var invalid = try world()
    let before = stateHash(invalid)
    var threw = false
    do { try invalid.setBoundaryDrag(BoundaryDragConfiguration(formDragShare: 1.5)) } catch KernelInputError.invalidParameters { threw = true }
    try expect(threw && stateHash(invalid) == before && invalid.bodies.allSatisfy { $0.kernel.parameters.formDragShare == 1.0 }, "an invalid drag must throw and leave every body unchanged")
    print("W72 \(firstRow) | orders=\(orders.count) orderIndependent12=true invalidThrows=true")
}

private func testW73OrientationHoldFollowsGasMass() throws {
    // Orchestrator ruling 19: after the gas variable-mass update at a piece start, a body's orientation hold is rebased with
    // the updated masses (the weights of z, I_p and k_theta, c_theta, tau_max of every locking input follow I(x0), as D_w
    // does), keeping theta(x0) and the target continuous and booking E_OH(x0; new) - E_OH(x0; old) in handWork as
    // `admissionEnergy` is booked. A round on the mole path (zero gravity, World default drag) spins at 4 rad/s and is taken
    // by a grab at its top vertex (static target) or by a move anchor (static target) with that input's rotation setting
    // off, and gets toMax; 1 substep, 72 pieces. On every piece (a) the hold's weights are the updated masses (bitwise) and
    // I_p, k_theta, c_theta, tau_max, tau_d equal the independent values from I(x0) of the updated masses and the anchor
    // lever arm about the updated centroid (1e-12 relative); (b) theta(x0) of the new hold equals that of the committed
    // hold and the target stays 0 (1e-12 rad); (c) from piece 1 on (no hand event, static targets, no target rate) handWork
    // equals the independent switched energy E_OH(x0; new) - E_OH(x0; committed) (1e-12 relative to the sum of |switch|).
    // The mass grows by more than 20%, k_theta as well ((a)), and Sum |switch| exceeds 10% of the largest E_OH(x0) ((c)).
    // (d) The one ledger closes over 8, 16 and 32 substeps (frames 1 to 12, spin 2 rad/s, hand and toMax from frame 1) at
    // first order with gasInputWork above ten times the residual; massAccretionLoss, handWork and handDissipation are
    // registered (the residual is the numerical error of the 0.16 J gas input as in W69 (c), so (c) checks the switched
    // energy piece by piece).
    let f = try gasFixture()
    var rows: [String] = []
    for kind in HandKind.allCases {
        let locked = kind == .grab ? HandRotationSettings(allowRotationWhileMoving: true, allowSpinWhileGrabbed: false)
            : HandRotationSettings(allowRotationWhileMoving: false, allowSpinWhileGrabbed: true)
        func start(spin: Double) throws -> World {
            var kernel = try gasKernel(f, frame: .normal, velocities: nil, drag: true)
            kernel.state.velocities = gasSwirl(kernel.state.positions, translation: .zero, spin: spin, radial: 0.0)
            var world = try World(bodies: [kernel], configuration: WorldConfiguration(handRotation: locked), weightRatios: [f.ratio])
            world.setGasSettings(WorldGasSettings())
            world.registerGas(body: 0, registration: f.registration, molePath: true)
            return world
        }
        /// The hand on the committed body: a grab at its top vertex or a move anchor, both with the target where they are.
        func hand(_ world: World) -> HandAnchor {
            let kernel = world.bodies[0].kernel
            let top = kernel.state.positions.indices.max { kernel.state.positions[$0].y < kernel.state.positions[$1].y }!
            return kind == .grab ? handGrabAt(kernel, vertex: top) : HandAnchor.move(kernel: kernel, gravity: gStandard)
        }
        var world = try start(spin: 4.0)
        let anchor = hand(world)
        world.gasRamp(body: 0, to: .maximum)
        world.beginHand(kind, anchor, body: 0)
        var worstWeights = 0, worstCoefficient = 0.0, worstAngle = 0.0, worstTarget = 0.0, worstWork = 0.0
        var massPieces = 0, switchSum = 0.0, switchScale = 0.0, largestEnergy = 0.0
        var stiffnessRange = (Double.infinity, 0.0), massRange = (Double.infinity, 0.0)
        var works: [(booked: Double, independent: Double)] = []
        for piece in 0..<72 {
            var probe = world
            _ = probe.applyGasMassUpdate()
            let updated = probe.bodies[0].kernel.state.inverseMasses
            let x0 = world.bodies[0].kernel.state.positions
            guard let committed = world.hands.orientation[0] else { throw TestFailure.assertion("\(kind): piece \(piece): the locking input must hold the orientation") }
            let committedTarget = world.hands.orientationTarget[0]
            if updated != world.bodies[0].kernel.state.inverseMasses { massPieces += 1 }
            let r = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(r.stopReason.isSuccess && r.segments.count == 1, "piece \(piece): \(r.stopReason)")
            guard let hold = world.hands.orientation[0] else { throw TestFailure.assertion("\(kind): piece \(piece): the hold must stay") }
            if hold.masses != hold.particles.map({ 1.0 / updated[$0] }) { worstWeights += 1 }
            var centroid = Vec2.zero, mass = 0.0
            for p in hold.particles { centroid += x0[p] / updated[p]; mass += 1.0 / updated[p] }
            centroid = centroid / mass
            let inertia = hold.particles.reduce(0.0) { $0 + (x0[$1] - centroid).lengthSquared / updated[$1] }
            let arm = kind == .move ? 0.0 : (anchor.anchor(positions: x0) - centroid).length
            let ia = inertia + mass * arm * arm
            let omega = HandAnchor.angularFrequency
            let lever = max(sqrt(inertia / mass), arm)
            let expected = [inertia, omega * omega * ia, 2.0 * HandAnchor.dampingRatio * omega * ia, anchor.forceCap * lever, anchor.dampingCap * lever]
            let k = hold.coefficients
            let actual = [hold.polarInertia, k.stiffness, k.damping, k.torqueCap, k.dampingCap]
            for (a, e) in zip(actual, expected) { worstCoefficient = max(worstCoefficient, abs(a - e) / abs(e)) }
            worstAngle = max(worstAngle, abs(OrientationHold.wrappedDifference(hold.z(x0), committed.angle(x0))))
            worstTarget = max(worstTarget, abs(world.hands.orientationTarget[0] - committedTarget), abs(committedTarget))
            let switched = hold.energy(x0, target: committedTarget) - committed.energy(x0, target: committedTarget)
            largestEnergy = max(largestEnergy, hold.energy(x0, target: committedTarget))
            if piece > 0 {
                works.append((r.segments[0].handWork, switched))
                switchSum += switched
                switchScale += abs(switched)
            }
            stiffnessRange = (min(stiffnessRange.0, k.stiffness), max(stiffnessRange.1, k.stiffness))
            massRange = (min(massRange.0, mass), max(massRange.1, mass))
        }
        for w in works { worstWork = max(worstWork, abs(w.booked - w.independent) / switchScale) }
        try expect(massPieces >= 60 && massRange.1 >= 1.2 * massRange.0 && largestEnergy > 0.0,
                   "\(kind): the fixture must grow the mass under a loaded hold: \(massPieces) pieces, mass \(massRange), largest E_OH(x0) \(largestEnergy) J")
        try expect(worstWeights == 0 && worstCoefficient <= 1e-12 && stiffnessRange.1 >= 1.2 * stiffnessRange.0,
                   "\(kind): (a) the hold must follow the updated masses: \(worstWeights) pieces with stale weights, worst coefficient \(worstCoefficient), k_theta \(stiffnessRange)")
        try expect(worstAngle <= 1e-12 && worstTarget <= 1e-12, "\(kind): (b) the rebase must keep theta(x0) and the target: angle \(worstAngle) rad, target \(worstTarget) rad")
        try expect(switchScale >= 0.1 * largestEnergy && worstWork <= 1e-12,
                   "\(kind): (c) handWork must book E_OH(x0; new) - E_OH(x0; committed): worst \(worstWork) of Sum |switch| \(switchScale) J (largest E_OH(x0) \(largestEnergy) J)")
        func ledger(substeps: Int) throws -> UnifiedLedger {
            var w = try start(spin: 2.0)
            // A first frame takes the Kernel masses to M(n0) (the fixture starts from the phase-2 standard mass), as in W69.
            _ = w.step(dt: frameDt, substeps: substeps, gravity: .zero)
            return try unifiedLedgerRun(&w, frames: 1...12, substeps: substeps) { w, frame in
                if frame == 1 {
                    w.gasRamp(body: 0, to: .maximum)
                    w.beginHand(kind, hand(w), body: 0)
                }
            }
        }
        let runs = try [8, 16, 32].map { try ledger(substeps: $0) }
        let closure = try expectUnifiedClosure("\(kind)", runs, matter: ["gasInputWork"])
            + " massAccretionLoss=\(runs[2].rows["massAccretionLoss"]!) handWork=\(runs[2].rows["handWork"]!) handDissipation=\(runs[2].rows["handDissipation"]!)"
        rows.append("\(kind): massPieces=\(massPieces) inertialMass=\(massRange.0)...\(massRange.1) kTheta=\(stiffnessRange.0)...\(stiffnessRange.1) staleWeightPieces=\(worstWeights) worstCoefficientRel=\(worstCoefficient) worstAngle=\(worstAngle) worstTarget=\(worstTarget) switchSum=\(switchSum) switchAbs=\(switchScale) largestEOH=\(largestEnergy) worstWorkRel=\(worstWork) | \(closure)")
    }
    print("W73 " + rows.joined(separator: " | "))
}


// MARK: Newton outer cap gates NB1-NB5 (docs/handoff/v2-newton-budget-policy-design-2026-09-24.md 5.1)

/// A body as the P3-A runner builds it (phase3-p3a-friction-2026-09-24/dynamic/FrictionMain.swift `assetBody`, rotation
/// 0): 271 face construction, knot distance rows only, the 1.x standard inertial mass over the latex shares, asset air
/// drag 0.5 rho 0.47 A_normal, tau 0.04, keyframe `.normal` with fill 0.5; the runner's rotation by 0 about the mass
/// centroid is kept for the same rounding; `place` maps the rotated keyframe to a translation.
private func runnerBody(_ shape: String, velocity: Vec2 = .zero, place: ([Vec2]) -> Vec2) throws -> (kernel: Kernel, ratio: Double) {
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/\(shape)-standard-mass.json"))) as! [String: Any]
    func number(_ key: String) -> Double { (json[key] as! NSNumber).doubleValue }
    let inertial = number("inertial_mass_kg")
    let airDrag = 0.5 * number("default_air_density_kg_m3") * 0.47 * number("normal_net_area_m2")
    let asset = try loadAsset(shape)
    let original = try asset.makeSharedInflationReference()
    var reference = original
    reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
    let latexMass = asset.materialMasses.reduce(0.0, +)
    let masses = asset.materialMasses.map { $0 * inertial / latexMass }
    let keyframe = asset.materialPositions(for: .normal)
    let center = zip(keyframe, masses).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / inertial
    let rotated = keyframe.map { p -> Vec2 in
        let q = p - center
        return center + Vec2(x: cos(0.0) * q.x - sin(0.0) * q.y, y: sin(0.0) * q.x + cos(0.0) * q.y)
    }
    let translation = place(rotated)
    var particles = asset.makeMaterialState(frame: .normal)
    particles.positions = rotated.map { $0 + translation }
    particles.previousPositions = particles.positions
    for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
    particles.velocities = Array(repeating: velocity, count: particles.positions.count)
    var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
    kernel.setFill(0.5)
    return (kernel, number("weight_to_inertia_ratio"))
}

private func pointBounds(_ points: [Vec2]) -> (lower: Vec2, upper: Vec2) {
    (Vec2(x: points.map(\.x).min()!, y: points.map(\.y).min()!), Vec2(x: points.map(\.x).max()!, y: points.map(\.y).max()!))
}

/// The P3-A FD5 squeeze with both friction sliders at 100 (mu_cap = 24.75; the runner's `squeeze-b100w100`): two round
/// normal at zero gravity 20 mm apart, grabbed at their outermost vertices (compliance 2e-5 m/N), the targets move 60 mm
/// each toward the other over 0.5 s and then hold. The World's boundary drag is `.decision270` (phi_f = 0): the design's
/// evidence was taken at 479169a, before the boundary drag merge, and with the default BFD the first 80 frames of this
/// squeeze never reach the cap (newton-budget-impl-2026-09-25/README.md); every other field is the World default (cap 64).
private struct SqueezeFixture {
    var world: World
    let grabVertices: [Int]
    let starts: [Vec2]

    init(cap: Int? = nil, maxSplitDepth: Int? = nil, diagnostics: WorldDiagnostics = .all) throws {
        let a = try runnerBody("round") { _ in .zero }
        let aBounds = pointBounds(a.kernel.state.positions)
        let b = try runnerBody("round") { p in Vec2(x: aBounds.upper.x + 0.020 - pointBounds(p).lower.x, y: 0.0) }
        let asset = try loadAsset("round")
        let pa = a.kernel.state.positions, pb = b.kernel.state.positions
        grabVertices = [asset.rings[0].indices.min { pa[$0].x < pa[$1].x }!, asset.rings[0].indices.max { pb[$0].x < pb[$1].x }!]
        starts = [pa[grabVertices[0]], pb[grabVertices[1]]]
        var configuration = WorldConfiguration(boundaryDrag: .decision270)
        configuration.balloonFriction = FrictionCoefficient.mu(slider: 100.0)
        configuration.windowFriction = FrictionCoefficient.mu(slider: 100.0)
        if let cap { configuration.outerIterationCap = cap }
        if let maxSplitDepth { configuration.maxSplitDepth = maxSplitDepth }
        configuration.diagnostics = diagnostics
        world = try World(bodies: [a.kernel, b.kernel], configuration: configuration, weightRatios: [a.ratio, b.ratio])
    }

    /// One runner frame: the grab targets at the frame end, then two pieces.
    mutating func frame() -> WorldStepResult {
        let end = world.time + frameDt
        for b in 0..<2 {
            let target = starts[b] + Vec2(x: (b == 0 ? 1.0 : -1.0) * 0.060 * min(end / 0.5, 1.0), y: 0.0)
            world.setGrab(GrabConstraint(vertex: grabVertices[b], target: target, compliance: PrototypeDefaults.grabCompliance), body: b)
        }
        return world.step(dt: frameDt, substeps: 2, gravity: .zero)
    }
}

/// Smallest signed area ratio (current over rest) of any material triangle of any body.
private func minimumTriangleAreaRatio(_ world: World) -> Double {
    var worst = Double.infinity
    for body in world.bodies {
        let rest = body.kernel.reference.restPositions
        for t in body.kernel.reference.triangleConstraints {
            let indices = [t.i0, t.i1, t.i2]
            worst = min(worst, Geometry.signedArea(positions: body.kernel.state.positions, indices: indices) / Geometry.signedArea(positions: rest, indices: indices))
        }
    }
    return worst
}

/// Runs `frames` squeeze frames; every frame must advance.
private func squeezeRun(frames: Int) throws -> (fixture: SqueezeFixture, steps: [WorldStepResult], minimumTriangleRatio: Double, residuals: [Double]) {
    var fixture = try SqueezeFixture()
    var steps: [WorldStepResult] = []
    var worst = Double.infinity
    // Unified ledger of W67 (zero gravity): residual after every frame, Delta KE + Delta Pi + Sum ledgerDissipation -
    // Sum ledgerInput.
    let kinetic0 = kineticEnergy(fixture.world)
    let stored0 = fixture.world.storedEnergy(positions: fixture.world.bodies.map(\.kernel.state.positions))
    var dissipation = 0.0, input = 0.0
    var residuals: [Double] = []
    for frame in 1...frames {
        let result = fixture.frame()
        try expect(result.stopReason.isSuccess && result.failure == nil, "squeeze frame \(frame) must advance: \(result.stopReason) \(result.failedPieces.map { "\($0.reason.rawValue)@\($0.splitDepth)" })")
        let positions = fixture.world.bodies.map(\.kernel.state.positions)
        try expect(fixture.world.endStateViolation(positions) == nil, "squeeze frame \(frame): the committed state must be legal (no crossing): \(String(describing: fixture.world.endStateViolation(positions)))")
        worst = min(worst, minimumTriangleAreaRatio(fixture.world))
        for segment in result.segments {
            dissipation += segment.ledgerDissipation
            input += segment.ledgerInput
        }
        residuals.append(kineticEnergy(fixture.world) - kinetic0 + fixture.world.storedEnergy(positions: positions) - stored0 + dissipation - input)
        steps.append(result)
    }
    return (fixture, steps, worst, residuals)
}

private func testNB1SqueezeSplitsInsteadOfCommittingUnconverged() throws {
    // FD5 100/100 for 80 frames (the design's base stopped at frame 75: a segment whose 8 outers, all shortened by the
    // triangle scale, pressed a triangle of B from area ratio 0.39 to 0.091 was committed unconverged, and its velocity
    // made the next seed infeasible down to depth 3). With the cap: no stop, every committed piece and every island solve
    // converged, at least one solve reaches the cap (outerBudgetExhausted) and the halves converge, the committed states
    // keep every triangle at area ratio >= 0.2 and stay legal.
    let run = try squeezeRun(frames: 80)
    let pieces = run.steps.flatMap(\.segments)
    let unconverged = pieces.filter { $0.stopReason != .converged || $0.islandSolves.contains { $0.stopReason != .converged } }
    try expect(unconverged.isEmpty, "every committed piece and island solve must be converged: \(unconverged.map { "t=\($0.time) \($0.stopReason.rawValue)" })")
    try expect(run.steps.allSatisfy { $0.stopReason == .converged }, "every step must be converged: \(Set(run.steps.map(\.stopReason.rawValue)))")
    var exhausted: [String] = []
    for (frame, step) in run.steps.enumerated() {
        for (k, piece) in step.failedPieces.enumerated() where piece.reason == .outerBudgetExhausted {
            exhausted.append("frame \(frame + 1) t=\(piece.time) depth=\(piece.splitDepth) outers=\(piece.outerIterations)")
            // The halves of the exhausted piece are the next failed or committed pieces of this step; the step advanced, so
            // they converged (checked above); the split cause is recorded.
            try expect(step.splitCauses.contains(.outerBudgetExhausted), "frame \(frame + 1) piece \(k): the exhausted piece must be split")
        }
    }
    try expect(!exhausted.isEmpty, "the squeeze must reach the cap at least once and split")
    try expect(run.minimumTriangleRatio >= 0.2, "every committed state must keep its triangles at area ratio >= 0.2: \(run.minimumTriangleRatio)")
    let splits = run.steps.reduce(0) { $0 + $1.splits }
    print("NB1 frames=80 pieces=\(pieces.count) splits=\(splits) splitCauses=\(run.steps.flatMap(\.splitCauses).map(\.rawValue)) exhausted=[\(exhausted.joined(separator: "; "))] maxOuter=\(pieces.map(\.maximumOuterIterations).max()!) extended=\(pieces.reduce(0) { $0 + $1.extendedOuterIterations }) failedOuter=\(run.steps.reduce(0) { $0 + $1.failedOuterIterations }) minimumTriangleRatio=\(run.minimumTriangleRatio) finalCentroids=\(run.fixture.world.bodies.map { massCenter($0.kernel.state.positions, $0.kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }) })")
}

/// The single-ball landing of NB2: round normal (runner construction, World defaults with the default friction) whose
/// lowest point starts 20 mm above the ground, `frames` frames under gravity with the outer cap `cap` (nil: the default).
private func landingRun(cap: Int?, frames: Int) throws -> (states: [[ParticleState]], steps: [WorldStepResult]) {
    let body = try runnerBody("round") { _ in .zero }
    var configuration = withFriction(WorldConfiguration())
    configuration.ground = Ground(y: body.kernel.state.positions.map(\.y).min()! - 0.020)
    if let cap { configuration.outerIterationCap = cap }
    var world = try World(bodies: [body.kernel], configuration: configuration, weightRatios: [body.ratio])
    var states: [[ParticleState]] = []
    var steps: [WorldStepResult] = []
    for frame in 1...frames {
        let result = world.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -9.80665))
        try expect(result.stopReason.isSuccess, "landing cap \(cap ?? configuration.outerIterationCap) frame \(frame) must advance: \(result.stopReason)")
        states.append(world.bodies.map(\.kernel.state))
        steps.append(result)
    }
    return (states, steps)
}

private func bitwiseEqual(_ a: [Vec2], _ b: [Vec2]) -> Bool {
    a.count == b.count && zip(a, b).allSatisfy { $0.x.bitPattern == $1.x.bitPattern && $0.y.bitPattern == $1.y.bitPattern }
}

private func testNB2CapLeavesSolvesWithinTheBudgetBitwise() throws {
    // A fixture whose every island solve converges within the nominal budget B = 8 runs bitwise identically with the cap
    // C = 8 and the default C = 64: the cap only acts after the B-th outer iteration (design 2, common point of every
    // candidate).
    let frames = 60
    let tight = try landingRun(cap: 8, frames: frames)
    let wide = try landingRun(cap: nil, frames: frames)
    let outers = (tight.steps + wide.steps).flatMap(\.segments).flatMap(\.islandSolves).map(\.outerIterations)
    try expect(outers.max()! <= 8, "the fixture must converge within the budget 8 in both runs: \(outers.max()!)")
    try expect((tight.steps + wide.steps).allSatisfy { $0.splits == 0 && $0.failedPieces.isEmpty }, "the fixture must not split")
    for frame in 0..<frames {
        for (p, q) in zip(tight.states[frame], wide.states[frame]) {
            try expect(bitwiseEqual(p.positions, q.positions) && bitwiseEqual(p.velocities, q.velocities), "frame \(frame + 1): C = 8 and the default C must be bitwise equal")
        }
        try expect(tight.steps[frame].segments.map(\.outer.count) == wide.steps[frame].segments.map(\.outer.count), "frame \(frame + 1): outer counts must agree")
    }
    let solves = outers.count / 2
    let histogram = Dictionary(grouping: wide.steps.flatMap(\.segments).flatMap(\.islandSolves).map(\.outerIterations), by: { $0 }).mapValues(\.count).sorted { $0.key < $1.key }
    print("NB2 frames=\(frames) islandSolves=\(solves) maxOuter=\(outers.max()!) outerHistogram=\(histogram.map { "\($0.key):\($0.value)" }.joined(separator: ",")) bitwise=true")
}

private func testNB3ReboundConvergesUnderTheCap() throws {
    // W58 rewritten (design 5.2; W58 removed in NB-I2): the D13 rebound with the default friction and without friction;
    // with the default cap no piece is `completed` (every piece converged), and the restitution agrees with the reference
    // at twice the cap within 1e-3 relative (the design's C = 32 against 64; the default is 64, README), the end positions
    // within 1e-5 m (W58's bound). W58's slip-state prediction check moves from the count of pieces that used up the
    // budget 8 to the Newton work: with friction the extended outer iterations (beyond the nominal budget B) may exceed
    // the frictionless ones by at most 8 (NB-I2: 4 against 2; with the exact direction alone, red control RA13, 47).
    let referenceCap = 2 * WorldConfiguration().outerIterationCap
    let frames = 16
    var report: [String] = []
    var extended: [Double: Int] = [:]
    for balloon in [defaultBalloonFriction, 0.0] {
        let run = try frictionRebound(frames: frames, balloon: balloon)
        let reference = try frictionRebound(cap: referenceCap, frames: frames, balloon: balloon)
        let notConverged = run.pieces.filter { $0.stopReason != .converged }.count
        let frictionPieces = run.pieces.filter { $0.frictionFrames > 0 }.count
        try expect(notConverged == 0, "mu \(balloon): every piece must be converged under the cap: \(notConverged)")
        if balloon > 0.0 { try expect(frictionPieces >= 6, "the impact must build friction frames: \(frictionPieces)") }
        let difference = abs(run.restitution - reference.restitution)
        try expect(difference <= 1e-3 * abs(reference.restitution), "mu \(balloon): restitution \(run.restitution) must agree with the cap \(referenceCap) reference \(reference.restitution)")
        var worst = 0.0
        for (p, q) in zip(run.world.bodies, reference.world.bodies) {
            worst = max(worst, maxDistance(p.kernel.state.positions, q.kernel.state.positions))
        }
        try expect(worst <= 1e-5, "mu \(balloon): end positions must agree with the cap \(referenceCap) reference: \(worst) m")
        extended[balloon] = run.pieces.reduce(0) { $0 + $1.extendedOuterIterations }
        report.append("mu=\(balloon) e(C)=\(run.restitution) e(2C)=\(reference.restitution) maxEndPositionDifference=\(worst)m frictionPieces=\(frictionPieces) splits=\(run.steps.reduce(0) { $0 + $1.splits }) maxOuter=\(run.pieces.map(\.maximumOuterIterations).max()!) extended=\(extended[balloon]!)")
    }
    let withFrictionExtended = extended[defaultBalloonFriction]!, frictionlessExtended = extended[0.0]!
    try expect(withFrictionExtended <= frictionlessExtended + 8,
               "with the slip-state prediction the frictional rebound may extend at most 8 outer iterations more than the frictionless one (\(frictionlessExtended)): \(withFrictionExtended)")
    print("NB3 frames=\(frames) " + report.joined(separator: " | "))
}

/// The P-STRUCT cost scene with three round normal (perf-struct-2026-09-24/ProfileMain.swift mode cost, count 3: two on
/// the ground 5 mm apart, one centred 5 mm above them; ground 2h below, gravity, World defaults, no friction).
private func threeBallWorld(drag: BoundaryDragConfiguration?) throws -> World {
    func body(_ place: ([Vec2]) -> Vec2) throws -> (kernel: Kernel, ratio: Double) {
        // ProfileMain's construction: the translation is added by makeMaterialState (no rotation).
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/round-standard-mass.json"))) as! [String: Any]
        func number(_ key: String) -> Double { (json[key] as! NSNumber).doubleValue }
        let inertial = number("inertial_mass_kg")
        let airDrag = 0.5 * number("default_air_density_kg_m3") * 0.47 * number("normal_net_area_m2")
        let asset = try loadAsset("round")
        let original = try asset.makeSharedInflationReference()
        var reference = original
        reference.distanceConstraints = original.distanceConstraints.filter { $0.region == .knot }
        let latexMass = asset.materialMasses.reduce(0.0, +)
        let translation = place(asset.materialPositions(for: .normal))
        var particles = asset.makeMaterialState(frame: .normal, translation: translation)
        particles.previousPositions = particles.positions
        for vertex in particles.inverseMasses.indices { particles.inverseMasses[vertex] *= latexMass / inertial }
        particles.velocities = Array(repeating: .zero, count: particles.positions.count)
        var kernel = try Kernel(state: particles, reference: reference, parameters: KernelParameters(dampingRate: 0.0, airDragCoefficient: airDrag, materialRelaxationTime: 0.04))
        kernel.setFill(0.5)
        return (kernel, number("weight_to_inertia_ratio"))
    }
    let a = try body { _ in .zero }
    let aBounds = pointBounds(a.kernel.state.positions)
    let pitch = aBounds.upper.x - aBounds.lower.x + 0.005
    let b = try body { _ in Vec2(x: pitch, y: 0.0) }
    let top = max(aBounds.upper.y, pointBounds(b.kernel.state.positions).upper.y)
    let c = try body { p in Vec2(x: 0.5 * pitch, y: top + 0.005 - pointBounds(p).lower.y) }
    var configuration = WorldConfiguration(boundaryDrag: drag)
    configuration.ground = Ground(y: aBounds.lower.y - 2.0 * hContact)
    return try World(bodies: [a.kernel, b.kernel, c.kernel], configuration: configuration, weightRatios: [a.ratio, b.ratio, c.ratio])
}

/// NB4 bookkeeping of one step: every island solve at most C outers; per piece the most outers of a solve, the solves at
/// or past B and the extension Sum max(0, n - B) over every island solve (merged-away ones included) agree with the
/// solve records, and every final island's solve record agrees with its run of per-outer records; the step's failed
/// outers are the sum over its failed pieces. Returns the extension summed over the step's committed pieces and the part
/// of it outside the last island solve of each piece.
private func checkOuterBookkeeping(_ step: WorldStepResult, budget: Int, cap: Int, _ label: String) throws -> (extended: Int, notLast: Int) {
    var extended = 0, notLast = 0
    for piece in step.segments {
        let counts = piece.islandSolves.map(\.outerIterations)
        try expect(counts.allSatisfy { $0 <= cap }, "\(label) t=\(piece.time): an island solve exceeds the cap \(cap): \(counts)")
        let expected = counts.reduce(0) { $0 + max(0, $1 - budget) }
        try expect(piece.extendedOuterIterations == expected, "\(label) t=\(piece.time): extendedOuterIterations \(piece.extendedOuterIterations) must be \(expected) (solves \(counts))")
        try expect(piece.maximumOuterIterations == (counts.max() ?? 0), "\(label) t=\(piece.time): maximumOuterIterations \(piece.maximumOuterIterations) vs \(counts)")
        try expect(piece.nominalBudgetFilledSolves == counts.filter { $0 >= budget }.count, "\(label) t=\(piece.time): nominalBudgetFilledSolves")
        // Per-outer records: the final islands' solves in island order, each a run starting at outer iteration 0.
        var runs: [Int] = []
        for record in piece.outer {
            if record.outerIteration == 0 { runs.append(1) } else { runs[runs.count - 1] += 1 }
            try expect(record.outerIteration == runs[runs.count - 1] - 1, "\(label) t=\(piece.time): per-outer records out of order")
        }
        try expect(runs.count == piece.islands.count, "\(label) t=\(piece.time): \(runs.count) outer runs for \(piece.islands.count) islands")
        for (island, count) in zip(piece.islands, runs) {
            let final = piece.islandSolves.filter { $0.bodies == island && !$0.superseded }
            try expect(final.count == 1 && final[0].outerIterations == count, "\(label) t=\(piece.time): island \(island) solve record \(final.map(\.outerIterations)) vs \(count) per-outer records")
        }
        try expect(piece.islandSolves.filter { !$0.superseded }.count == piece.islands.count, "\(label) t=\(piece.time): superseded marks")
        extended += piece.extendedOuterIterations
        notLast += counts.dropLast().reduce(0) { $0 + max(0, $1 - budget) }
    }
    let failed = step.failedPieces.reduce(0) { $0 + $1.outerIterations }
    try expect(step.failedOuterIterations == failed, "\(label): failedOuterIterations \(step.failedOuterIterations) must be \(failed)")
    for piece in step.failedPieces {
        let counts = piece.islandSolves.map(\.outerIterations)
        try expect(piece.outerIterations == counts.reduce(0, +) && counts.allSatisfy { $0 <= cap }, "\(label) failed t=\(piece.time): \(piece.outerIterations) vs \(counts)")
        if piece.reason == .outerBudgetExhausted {
            try expect(piece.islandSolves.last?.outerIterations == cap && piece.islandSolves.last?.stopReason == .outerBudgetExhausted, "\(label) failed t=\(piece.time): the exhausted solve must have used the cap")
        }
    }
    return (extended, notLast)
}

/// The NB4 merge chain (review N2): round normal A, B and C in a row (runner construction, World defaults with
/// `boundaryDrag = .decision270`, zero gravity, at rest), 3 mm from A to B and 1 mm from B to C; a grab (compliance
/// 2e-5 m/N) pulls A's rightmost vertex 20 mm to the right over one piece h. The x0/y boxes are apart, so the first
/// segment solves A, B and C alone; A's path reaches B ([0, 1] merged and solved), B's pushed path reaches C ([0, 1, 2]).
/// `bodies` keeps a subset of the three in their order (A, when kept, carries the grab).
private func mergeChainWorld(bodies kept: [Int] = [0, 1, 2]) throws -> World {
    let a = try runnerBody("round") { _ in .zero }
    let aBounds = pointBounds(a.kernel.state.positions)
    let b = try runnerBody("round") { p in Vec2(x: aBounds.upper.x + 0.003 - pointBounds(p).lower.x, y: 0.0) }
    let bBounds = pointBounds(b.kernel.state.positions)
    let c = try runnerBody("round") { p in Vec2(x: bBounds.upper.x + 0.001 - pointBounds(p).lower.x, y: 0.0) }
    let all = [a, b, c]
    var world = try World(bodies: kept.map { all[$0].kernel }, configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: kept.map { all[$0].ratio })
    if kept.first == 0 {
        let pa = a.kernel.state.positions
        let vertex = pa.indices.max { pa[$0].x < pa[$1].x }!
        world.setGrab(GrabConstraint(vertex: vertex, target: pa[vertex] + Vec2(x: 0.020, y: 0.0), compliance: PrototypeDefaults.grabCompliance), body: 0)
    }
    return world
}

private func testNB4OuterWorkBookkeeping() throws {
    // The Newton work readings against the per-outer records (design 5.1 NB4) on the NB1 squeeze, the NB3 rebound and the
    // first two pieces of the P-STRUCT three-ball scene, whose three separate islands extend past B on more than the last
    // island (at 479169a 11, 11 and 1 outers on its second piece: extension 6, the last island alone 0). No constant bound
    // on the total (the bound of design 2 (e) is far from reached).
    let budget = WorldConfiguration().outerIterationBudget, cap = WorldConfiguration().outerIterationCap
    var report: [String] = []
    let squeeze = try squeezeRun(frames: 80)
    var total = (extended: 0, notLast: 0, failed: 0)
    for (frame, step) in squeeze.steps.enumerated() {
        let r = try checkOuterBookkeeping(step, budget: budget, cap: cap, "squeeze frame \(frame + 1)")
        total = (total.extended + r.extended, total.notLast + r.notLast, total.failed + step.failedOuterIterations)
    }
    try expect(total.failed > 0 && squeeze.steps.flatMap(\.failedPieces).contains { $0.reason == .outerBudgetExhausted }, "the squeeze must spend outers on an exhausted piece")
    report.append("squeeze[extended=\(total.extended) notLastIsland=\(total.notLast) failedOuter=\(total.failed)]")
    let rebound = try frictionRebound(frames: 16)
    total = (0, 0, 0)
    for (frame, step) in rebound.steps.enumerated() {
        let r = try checkOuterBookkeeping(step, budget: budget, cap: cap, "rebound frame \(frame + 1)")
        total = (total.extended + r.extended, total.notLast + r.notLast, total.failed + step.failedOuterIterations)
    }
    report.append("rebound[extended=\(total.extended) notLastIsland=\(total.notLast) failedOuter=\(total.failed)]")
    var three = try threeBallWorld(drag: .decision270)
    let step = three.step(dt: frameDt, substeps: 2, gravity: Vec2(x: 0.0, y: -9.80665))
    try expect(step.stopReason.isSuccess, "three balls: \(step.stopReason)")
    let r = try checkOuterBookkeeping(step, budget: budget, cap: cap, "three balls")
    try expect(r.notLast > 0, "three balls: the fixture must extend past B on an island other than the last one: \(step.segments.map { $0.islandSolves.map(\.outerIterations) })")
    report.append("threeBalls[solves=\(step.segments.map { $0.islandSolves.map(\.outerIterations) }) extended=\(step.segments.map(\.extendedOuterIterations)) notLastIsland=\(r.notLast)]")
    // Merge chain (review N2): the extension counts the solves an island merge replaced (design 5.1 NB4), and each
    // superseded record is checked against an independent solve: the same bodies alone in a World of their own, whose
    // final island is that solve (the x0/y boxes of the three are apart, so every island starts from y = x0).
    var chain = try mergeChainWorld()
    let chainStep = chain.step(dt: hSegment, substeps: 1, gravity: .zero)
    try expect(chainStep.stopReason.isSuccess && chainStep.segments.count == 1, "merge chain: \(chainStep.stopReason) \(chainStep.segments.count) pieces")
    _ = try checkOuterBookkeeping(chainStep, budget: budget, cap: cap, "merge chain")
    let piece = chainStep.segments[0]
    try expect(piece.islandMerges == 2 && piece.islands == [[0, 1, 2]], "merge chain: A must merge with B and then with C: \(piece.islands) merges \(piece.islandMerges)")
    let superseded = piece.islandSolves.filter(\.superseded)
    try expect(superseded.map(\.bodies) == [[0], [1], [2], [0, 1]], "merge chain: superseded solves \(superseded.map(\.bodies))")
    for record in superseded {
        var alone = try mergeChainWorld(bodies: record.bodies)
        let aloneStep = alone.step(dt: hSegment, substeps: 1, gravity: .zero)
        let final = aloneStep.segments.first.map { $0.islandSolves.filter { !$0.superseded } } ?? []
        try expect(aloneStep.stopReason.isSuccess && aloneStep.segments.count == 1 && final.count == 1 && aloneStep.segments[0].outer.count == record.outerIterations,
                   "merge chain: the superseded solve \(record.bodies) (\(record.outerIterations) outers) must be the solve of those bodies alone: \(aloneStep.segments.map(\.outer.count))")
    }
    let supersededExtension = superseded.reduce(0) { $0 + max(0, $1.outerIterations - budget) }
    let finalExtension = piece.islandSolves.filter { !$0.superseded }.reduce(0) { $0 + max(0, $1.outerIterations - budget) }
    try expect(superseded.contains { $0.outerIterations > budget } && piece.extendedOuterIterations == supersededExtension + finalExtension,
               "merge chain: the extension \(piece.extendedOuterIterations) must include the superseded solves' \(supersededExtension) beyond the final island's \(finalExtension)")
    report.append("mergeChain[solves=\(piece.islandSolves.map { "\($0.bodies):\($0.outerIterations)\($0.superseded ? "s" : "")" }) extended=\(piece.extendedOuterIterations) superseded=\(supersededExtension)]")
    print("NB4 budget=\(budget) cap=\(cap) " + report.joined(separator: " "))
}

private func testNB6FrozenExhaustedIsland() throws {
    // Review N3: the frozen failure of an `outerBudgetExhausted` segment names the failed island and carries, per outer
    // iteration, q and every body's largest correction (design 4.1, 4.4; what the product's F4 reads), whether the
    // outer-convergence diagnostic is on or off (`WorldDiagnostics.none`, the performance setting). The NB1 squeeze with no
    // split (maxSplitDepth 0) runs 74 frames and freezes at frame 75, whose first piece uses all C outers (NB1).
    let cap = WorldConfiguration().outerIterationCap
    var frozen: [WorldFrozenSegment] = []
    var hashes: [String] = []
    for diagnostics in [WorldDiagnostics.all, .none] {
        var fixture = try SqueezeFixture(maxSplitDepth: 0, diagnostics: diagnostics)
        for frame in 1...74 {
            let result = fixture.frame()
            try expect(result.stopReason.isSuccess && result.splits == 0, "diagnostics \(diagnostics.outerConvergence) frame \(frame) must advance unsplit: \(result.stopReason)")
        }
        hashes.append(stateHash(fixture.world))
        let result = fixture.frame()
        guard result.stopReason == .outerBudgetExhausted, let failure = result.failure, let island = failure.exhaustedIsland else {
            throw TestFailure.assertion("diagnostics \(diagnostics.outerConvergence) frame 75 must freeze with outerBudgetExhausted and its exhausted island: \(result.stopReason) \(String(describing: result.failure?.reason))")
        }
        try expect(failure.reason == .outerBudgetExhausted && failure.splitDepth == 0, "frame 75: \(failure.reason) depth \(failure.splitDepth)")
        try expect(failure.islandSolves == [WorldIslandSolveRecord(bodies: [0, 1], outerIterations: cap, stopReason: .outerBudgetExhausted, superseded: false)] && failure.outerIterations == cap,
                   "frame 75: the one island solve must use the cap \(cap): \(failure.islandSolves) \(failure.outerIterations)")
        try expect(island.bodies == [0, 1] && island.correctionRatios.count == cap && island.maximumCorrectionByBody.count == cap
                   && island.maximumCorrectionByBody.allSatisfy { $0.count == 2 && $0.allSatisfy(\.isFinite) },
                   "frame 75: the exhausted island must name [0, 1] with C entries of 2 bodies: \(island.bodies) \(island.correctionRatios.count) \(island.maximumCorrectionByBody.map(\.count))")
        // q = max(|d|_inf / 1e-7 m, slip part) with |d|_inf the largest body correction; the cap ends unconverged.
        try expect(zip(island.correctionRatios, island.maximumCorrectionByBody).allSatisfy { $0.isFinite && $0 >= $1.max()! / Kernel.globalMaterialCorrectionTolerance },
                   "frame 75: every q must bound the correction part of the stop test")
        try expect(island.correctionRatios.last! > 1.0, "frame 75: the last outer must not satisfy the stop test: q \(island.correctionRatios.last!)")
        frozen.append(failure)
    }
    try expect(hashes[0] == hashes[1], "the outer-convergence diagnostic must not change the committed states")
    let on = frozen[0].exhaustedIsland!, off = frozen[1].exhaustedIsland!
    try expect(on.correctionRatios.map(\.bitPattern) == off.correctionRatios.map(\.bitPattern)
               && on.maximumCorrectionByBody.map { $0.map(\.bitPattern) } == off.maximumCorrectionByBody.map { $0.map(\.bitPattern) },
               "the exhausted island must be bitwise the same with the diagnostic off")
    let q = on.correctionRatios
    print("NB6 cap=\(cap) frozen=frame 75 t=\(frozen[0].time) bodies=\(on.bodies) entries=\(q.count) q[0]=\(q[0]) qMin=\(q.min()!) qLast=\(q.last!) lastByBody=\(on.maximumCorrectionByBody.last!) diagnosticsOffBitwise=true")
}

private func testNB5LedgerWithoutUnconvergedGain() throws {
    // The unified ledger (W67 definition) on the NB1 and NB3 fixtures: the accumulated residual stays <= 0 and no frame
    // raises it by more than 1e-4 J. A correct implementation still has small positive frame increments that do not depend
    // on the tolerance or the cap and shrink with h (FD5 up to 1.9e-5 J at 479169a, design 2 (e) and open question 5), so
    // the pieces are not required to be non-increasing; the unconverged commits the cap removes raised it by 1.9e-2 J
    // (base) and 1.3e-3 J (budget 64 commit of the slip cycle). The thresholds hold for these two fixtures only.
    var report: [String] = []
    let squeeze = try squeezeRun(frames: 80)
    func check(_ name: String, _ residuals: [Double]) throws {
        var previous = 0.0, worstJump = -Double.infinity, jumpFrame = 0, positives = 0
        for (frame, r) in residuals.enumerated() {
            let jump = r - previous
            if jump > 0.0 { positives += 1 }
            if jump > worstJump { worstJump = jump; jumpFrame = frame + 1 }
            previous = r
        }
        try expect(residuals.max()! <= 0.0, "\(name): the accumulated residual must stay <= 0 after every frame: \(residuals.max()!)")
        try expect(worstJump <= 1e-4, "\(name): frame \(jumpFrame) raises the residual by \(worstJump) J > 1e-4 J")
        report.append("\(name)[residual=\(residuals.last!) maxAccumulated=\(residuals.max()!) positiveFrames=\(positives) largestJump=\(worstJump)@\(jumpFrame)]")
    }
    try check("squeeze", squeeze.residuals)
    for balloon in [defaultBalloonFriction, 0.0] {
        var world = try reboundWorld(balloon: balloon)
        let kinetic0 = kineticEnergy(world)
        let stored0 = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var dissipation = 0.0, input = 0.0
        var residuals: [Double] = []
        for frame in 1...16 {
            let result = world.step(dt: frameDt, substeps: 2, gravity: .zero)
            try expect(result.stopReason.isSuccess, "rebound mu \(balloon) frame \(frame): \(result.stopReason)")
            for segment in result.segments { dissipation += segment.ledgerDissipation; input += segment.ledgerInput }
            residuals.append(kineticEnergy(world) - kinetic0 + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions)) - stored0 + dissipation - input)
        }
        try check("rebound mu=\(balloon)", residuals)
    }
    print("NB5 " + report.joined(separator: " "))
}

// MARK: Phase 3 H retreat, window separation and separation drive gates (design H.4; C4 and C5 of P3-C1)

/// Round-sized disc for the retreat gates: 32-gon of radius 0.15 m fanned to its centre, mu 60 N/m, 2 g per particle
/// (M = 0.066 kg), tau 0.04. The 1.x 18 mm safety margin and the free span are sized for balls of this width.
private func retreatDisc(center: Vec2 = .zero, radius: Double = 0.15, count: Int = 32, mass: Double = 2e-3, velocity: Vec2 = .zero) throws -> Kernel {
    let velocities = Array(repeating: velocity, count: count + 1)
    return try fanKernel(boundary: circle(center: center, radius: radius, count: count), center: center, mu: 60.0, mass: mass,
                         velocities: velocities, tau: 0.04)
}

/// World configuration of the retreat gates: the P3-M sliders (behind only unless both are asked for), window separation
/// and the standard separation drive, decision 270 drag, zero friction unless given, the ledger off unless asked for.
private func retreatConfiguration(squeeze: Double = 50, front: Bool = false, behind: Bool = true, behindProbability: Double = 90,
                                  windows: [KinematicWindow] = [], ground: Ground? = nil, windowFriction: Double = 0.0,
                                  drive: WorldSeparationDrive? = .standard, seed: UInt64 = 0x5EED_2026, ledger: Bool = false) -> WorldConfiguration {
    var c = WorldConfiguration(boundaryDrag: .decision270)
    // The path rule of a window admitted to a ball and moving 1 m/s needs thousands of work sub-intervals per piece; the
    // gates that do not read the ledger switch it off (diagnostic only, W49).
    c.diagnostics.ledger = ledger
    c.retreat = WorldRetreatConfiguration(settings: P3RetreatSettings(maxSqueezeSlider: squeeze, frontEnabled: front, behindEnabled: behind,
                                                                      behindProbability: behindProbability), seed: seed)
    c.windowSeparation = true
    c.separationDrive = drive
    c.windows = windows
    c.ground = ground
    c.windowFriction = windowFriction
    return c
}

/// Frame index at which repeated additions of the frame step first reach `target` (the controller's accumulation).
private func framesToReach(_ target: Double, dt: Double = frameDt) -> Int {
    var t = 0.0, k = 0
    while true {
        t += dt
        if t >= target { return k }
        k += 1
    }
}

private func translatedRectangle(_ r: WindowRectangle, _ d: Vec2) -> WindowRectangle {
    WindowRectangle(left: r.left + d.x, right: r.right + d.x, bottom: r.bottom + d.y, top: r.top + d.y)
}

/// Window of corner radius 2 mm translating through `rectangles` at the given times (constant outside).
private func pathWindow(_ path: [(Double, WindowRectangle)]) -> KinematicWindow {
    KinematicWindow(radius: 0.002, keyframes: path.map { WindowKeyframe(time: $0.0, rectangle: $0.1) })
}

private func eventName(_ e: WorldRetreatEvent) -> String {
    switch e.event {
    case let .retreat(layer, reason, blockers): return "retreat(\(e.body),\(layer.rawValue),\(reason.rawValue),\(blockers))"
    case let .returnToNormal(reason): return "return(\(e.body),\(reason.rawValue))"
    case .disabledReturn: return "disabledReturn(\(e.body))"
    }
}

/// One committed frame of a retreat gate: the step, the events it committed, the committed layers and body 0's controller
/// state and readings (the readings of this frame's start).
private struct RetreatFrame {
    let frame: Int
    let start: Double
    let result: WorldStepResult
    let events: [WorldRetreatEvent]
    let layers: [WorldLayer]
    let state: P3RetreatState
    let readings: P3RetreatReadings
}

/// H2 on one committed frame: every piece succeeded; the events sit on the first piece only; every piece reports the
/// committed layers (one layer per body in the frame); admitted pairs satisfy their filter; the event layers are the
/// committed layers; no crossing.
private func expectLayerAtomicity(_ world: World, _ result: WorldStepResult, events: [WorldRetreatEvent], label: String) throws {
    try expect(result.stopReason.isSuccess, "\(label): \(result.stopReason)")
    try expect(result.segments.dropFirst().allSatisfy { $0.retreatEvents.isEmpty } && (result.segments.first?.retreatEvents ?? []) == events,
               "\(label): the controller events must be committed with the first piece of the frame only")
    try expect(result.segments.allSatisfy { $0.layers == world.layers }, "\(label): every piece of the frame must carry the committed layers \(world.layers): \(result.segments.map(\.layers))")
    let filter = world.pairFilter
    for a in world.bodies.indices {
        for b in world.bodies.indices where b > a && filter.bodyAdmitted[a][b] {
            try expect(world.bodyPairFilter(a, b, filter), "\(label): body pair (\(a),\(b)) admitted across layers \(world.layers)")
        }
        for k in 0..<world.externalCount where world.pairAdmitted[a][k] {
            try expect(world.externalPairFilter(body: a, external: k, filter), "\(label): body \(a) admitted to external \(k) across layers")
        }
        if filter.groundAdmitted[a] { try expect(world.groundPairFilter(body: a, filter), "\(label): ground admitted for a removing body") }
    }
    // The last event of each body carries its committed layer (one step may retreat at its frame-end part and return at
    // a disable command, P3-M order); a body without a cause is on the normal layer or was placed by a layer command.
    for (k, e) in events.enumerated() where !events[(k + 1)...].contains(where: { $0.body == e.body }) {
        switch e.event {
        case let .retreat(layer, _, _): try expect(world.layers[e.body] == WorldLayer(layer), "\(label): retreat event layer \(layer) vs committed \(world.layers[e.body])")
        case .returnToNormal, .disabledReturn: try expect(world.layers[e.body] == .normal, "\(label): return event but layer \(world.layers[e.body])")
        }
    }
    try expect(world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "\(label): crossing in the committed state")
}

private func retreatFrames(_ world: inout World, frames: Int, gravity: Vec2 = .zero, label: String, command: (inout World, Int) -> Void = { _, _ in }) throws -> [RetreatFrame] {
    var records: [RetreatFrame] = []
    for frame in 0..<frames {
        command(&world, frame)
        let start = world.time
        let before = world.retreat.events.count
        let result = world.step(dt: frameDt, substeps: 2, gravity: gravity)
        let events = Array(world.retreat.events[before...])
        try expectLayerAtomicity(world, result, events: events, label: "\(label) frame \(frame)")
        records.append(RetreatFrame(frame: frame, start: start, result: result, events: events, layers: world.layers,
                                    state: world.retreat.states[0], readings: world.retreat.lastReadings[0]))
    }
    return records
}

private func firstFrame(_ records: [RetreatFrame], _ prefix: String) -> Int? {
    records.firstIndex { $0.events.contains { eventName($0).hasPrefix(prefix) } }
}

/// Mass-weighted rigid fit of `current` onto `reference` (2D Kabsch) and the largest remaining displacement (m).
private func deRigidMaximum(_ current: [Vec2], _ reference: [Vec2], inverseMasses: [Double]) -> Double {
    let weights = inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }
    let total = weights.reduce(0.0, +)
    let c = zip(current, weights).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    let r = zip(reference, weights).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / total
    var dot = 0.0, cross = 0.0
    for (k, w) in weights.enumerated() {
        let u = reference[k] - r, v = current[k] - c
        dot += w * (u.x * v.x + u.y * v.y)
        cross += w * (u.x * v.y - u.y * v.x)
    }
    let length = (dot * dot + cross * cross).squareRoot()
    let (cs, sn) = length > 0.0 ? (dot / length, cross / length) : (1.0, 0.0)
    var worst = 0.0
    for k in current.indices {
        let u = reference[k] - r
        worst = max(worst, (current[k] - (c + Vec2(x: cs * u.x - sn * u.y, y: sn * u.x + cs * u.y))).length)
    }
    return worst
}

private func maxVertexSpeed(_ world: World) -> Double {
    world.bodies.reduce(0.0) { m, b in zip(b.kernel.state.velocities, b.kernel.state.inverseMasses).reduce(m) { $1.1 > 0.0 ? max($0, $1.0.length) : $0 } }
}

/// The HD1 press: ground at y = 0, the retreat disc resting 2h above it (zero gravity), a 0.6 m wide window of corner
/// radius 2 mm starting 2 mm above the disc and moving down at `speed` to `holdBottom`, holding until `liftAt` and then
/// moving up to bottom 0.5 m at the same speed.
private func pressWorld(squeeze: Double, holdBottom: Double, speed: Double = 1.0, liftAt: Double = 0.6, left: Double = -0.3, right: Double = 0.3,
                        windowFriction: Double = 0.0, ledger: Bool = false) throws -> World {
    let disc = try retreatDisc(center: Vec2(x: 0.0, y: 0.15 + 2.0 * hContact))
    let start = WindowRectangle(left: left, right: right, bottom: 0.302 + 2.0 * hContact, top: 0.6)
    let pressed = translatedRectangle(start, Vec2(x: 0.0, y: holdBottom - start.bottom))
    let lifted = translatedRectangle(start, Vec2(x: 0.0, y: 0.5 - start.bottom))
    let down = (start.bottom - holdBottom) / speed, up = (0.5 - holdBottom) / speed
    let window = pathWindow([(0.0, start), (down, pressed), (max(liftAt, down), pressed), (max(liftAt, down) + up, lifted)])
    return try World(bodies: [disc], configuration: retreatConfiguration(squeeze: squeeze, windows: [window], ground: Ground(y: 0.0), windowFriction: windowFriction, ledger: ledger))
}

private func testHD1SqueezeRetreatAndReturn() throws {
    // Design HD1 on the retreat disc: slider 50, the window presses the disc onto the ground (hold at q about 0.6); the
    // disc is squeezed continuously, retreats once q >= 0.5 has been held 0.16 s, recovers behind, and returns only after
    // the 0.35 s dwell with the blocker's overlap ratio <= 0.30 and the free span met; no crossing, <= 2.86 changes/s.
    // H3: the switch piece books releaseEnergy = -E_AW(x0) of the removed window pair (1e-12 relative), and the kinetic
    // energy after the switch comes from the stored material and cavity energy, not from releaseEnergy.
    // P3-H follow-up: with the rigid-mode hold the disc recovers under the window instead of being thrown out from under
    // it, so the window lifts at 0.45 s (the disc is behind, excluded from it) and has cleared the disc and its free span
    // before the 0.35 s dwell ends: the dwell decides the return again (red control RH1).
    var world = try pressWorld(squeeze: 50, holdBottom: 0.12, liftAt: 0.45)
    var switchCheck = ""
    var storedBefore = 0.0, storedAfter = 0.0, kineticAfter = 0.0, releaseBooked = 0.0
    var records: [RetreatFrame] = []
    for frame in 0..<150 {
        let before = world
        let x0 = world.bodies.map(\.kernel.state.positions)
        let r = try retreatFrames(&world, frames: 1, label: "HD1")[0]
        records.append(RetreatFrame(frame: frame, start: r.start, result: r.result, events: r.events, layers: r.layers, state: r.state, readings: r.readings))
        if r.events.contains(where: { eventName($0).hasPrefix("retreat") }) {
            let piece = r.result.segments[0]
            let removed = piece.pairTransitions.filter { $0.from == .admitted && $0.to == .excluded }
            let expectedEnergy = before.externalEnergy(positions: x0, external: before.committedExternal, obstacle: 0)
            try expect(removed.count == 1 && removed[0].pair == .external(body: 0, external: 0), "HD1: the retreat must exclude exactly the window pair: \(piece.pairTransitions)")
            try expect(expectedEnergy > 0.0 && abs(piece.releaseEnergy + expectedEnergy) <= 1e-12 * expectedEnergy && piece.releaseEnergy == removed[0].switchedEnergy,
                       "HD1 H3: releaseEnergy \(piece.releaseEnergy) must be -E_AW(x0) = \(-expectedEnergy)")
            storedBefore = before.storedEnergy(positions: x0)
            releaseBooked = piece.releaseEnergy
            // Review H3: the stored-energy jump of the switch at x0 (the pair filter after the switch minus before, same
            // window frame) is exactly the booked releaseEnergy, independent of the substeps; an unbooked, doubly booked
            // or extra switched energy of the switch shows here although the release's integration error hides it.
            let jump = world.storedEnergy(positions: x0, external: before.committedExternal) - storedBefore
            try expect(abs(jump - piece.releaseEnergy) <= 1e-12 * storedBefore,
                       "HD1 H3: the stored-energy jump \(jump) J of the switch at x0 must be the booked releaseEnergy \(piece.releaseEnergy) J")
            switchCheck = "releaseEnergy=\(piece.releaseEnergy) E_AW(x0)=\(expectedEnergy) storedJumpAtX0=\(jump)"
        }
    }
    let names = records.flatMap { $0.events.map(eventName) }
    try expect(names == ["retreat(0,behind,squeeze,[0])", "return(0,squeeze)"], "HD1: one squeeze retreat to the back layer and one return: \(names)")
    let trigger = firstFrame(records, "retreat")!, back = firstFrame(records, "return")!
    // Squeeze onset: the first frame whose reading has q >= 0.5 (the controller's lastSqueeze); it must hold to the trigger.
    // The squeeze run that ends at the retreat: every frame of it reads q >= 0.5 and the integral was 0 before it.
    var onset = trigger
    while onset > 0 && records[onset - 1].state.lastSqueeze >= 0.5 && records[onset - 1].state.compressionDuration > 0.0 { onset -= 1 }
    try expect(trigger == onset + framesToReach(P3RetreatTiming.squeezeDelay) && (onset == 0 || records[onset - 1].state.compressionDuration == 0.0),
               "HD1: the retreat must come 0.16 s after the squeeze onset: onset \(onset), trigger \(trigger)")
    // Return: the first frame after the dwell whose reading has the blocker's overlap ratio <= 0.30 and the free span met.
    var dwell = 0.0
    var expectedReturn: Int?
    for k in (trigger + 1)..<records.count {
        dwell += frameDt
        let r = records[k].readings
        let box = P3RetreatRect.bounding(r.boundary)
        let overlap = P3RetreatController.overlapRatio(r.windows, box: box) { $0.id == 0 }
        let reference = max(P3RetreatController.projectedWidth(r.freeShape, along: Vec2(x: 1, y: 0)), box.width)
        let span = P3RetreatController.freeSpanWidth(r.windows, zone: box.expanded(by: P3RetreatTiming.safetyMargin), minVerticalOverlap: 0.5) { $0.id == 0 }
        if dwell >= P3RetreatTiming.minimumDwell && overlap <= P3RetreatTiming.squeezeReleaseMaxOverlap && span >= reference { expectedReturn = k; break }
    }
    try expect(back == expectedReturn, "HD1: return at frame \(back), expected \(String(describing: expectedReturn)) (dwell, overlap <= 0.30, free span)")
    try expect(records[trigger..<back].allSatisfy { $0.layers == [.back] } && records[back...].allSatisfy { $0.layers == [.normal] }, "HD1: layers")
    let duration = Double(records.count) * frameDt
    try expect(2.0 / duration <= 2.86, "HD1: layer changes per second")
    // Recovery behind: the squeeze reading falls under 0.1 before the return; the window pair is admitted again by the end.
    let qBeforeReturn = P3RetreatController.projectedWidth(records[back].readings.boundary, along: Vec2(x: 0, y: 1)) / 0.3
    try expect(1.0 - qBeforeReturn < 0.1 && world.pairState(body: 0, external: 0) == .admitted, "HD1: recovered behind (height ratio \(qBeforeReturn)) and the window pair admitted again: \(world.pairState(body: 0, external: 0))")
    // H3: over the 0.25 s after the switch the stored energy falls by at least the kinetic energy gained, and the peak
    // kinetic gain exceeds ten times |releaseEnergy| (it comes from the material and cavity energy, not from the release).
    var probe = try pressWorld(squeeze: 50, holdBottom: 0.12)
    for _ in 0..<trigger { _ = probe.step(dt: frameDt, substeps: 2, gravity: .zero) }
    let kinetic0 = kineticEnergy(probe)
    var peakGain = 0.0, dropAtPeak = 0.0
    for _ in 0..<30 {
        _ = probe.step(dt: frameDt, substeps: 2, gravity: .zero)
        let gain = kineticEnergy(probe) - kinetic0
        if gain > peakGain { peakGain = gain; dropAtPeak = storedBefore - probe.storedEnergy(positions: probe.bodies.map(\.kernel.state.positions)) }
    }
    // The ledger residual of the switch frame is the implicit Euler numerical dissipation of the release (the disc
    // expands from q about 0.6 once the window barrier is gone): rerun from the switch-frame start with 8, 16 and 32
    // substeps it shrinks and approaches first order (r(16)/r(32) in [1.5, 2.5]), while the same frame at slider 100
    // (no switch) closes to about 1e-6 J. It is pre-asymptotic and about 1000 times |releaseEnergy|, so the residual does
    // not check the switch bookkeeping; the stored-energy jump above does.
    var residuals: [Double] = [], control: [Double] = []
    for substeps in [8, 16, 32] {
        for slider in [50.0, 100.0] {
            var switched = try pressWorld(squeeze: slider, holdBottom: 0.12)
            for _ in 0..<trigger { _ = switched.step(dt: frameDt, substeps: 2, gravity: .zero) }
            switched.setDiagnostics(.all)
            let run = try unifiedLedgerRun(&switched, frames: trigger...trigger, substeps: substeps) { _, _ in }
            if slider == 50.0 {
                try expect(run.rows["releaseEnergy"] == releaseBooked, "HD1 H3: the rerun at \(substeps) substeps must switch at the same frame: \(String(describing: run.rows["releaseEnergy"]))")
                residuals.append(run.residual)
            } else {
                control.append(run.residual)
            }
        }
    }
    try expect(dropAtPeak >= peakGain && peakGain >= 10.0 * abs(releaseBooked),
               "HD1 H3: stored drop \(dropAtPeak) J must cover the kinetic gain \(peakGain) J, which must exceed 10 |releaseEnergy| = \(10.0 * abs(releaseBooked))")
    try expect(abs(residuals[1]) < abs(residuals[0]) && abs(residuals[2]) < abs(residuals[1]) && residuals[1] / residuals[2] >= 1.5 && residuals[1] / residuals[2] <= 2.5
               && control.allSatisfy { abs($0) <= 1e-5 },
               "HD1 H3: the switch frame's residual must shrink toward first order (implicit Euler): \(residuals), control without switch \(control)")
    let gained = peakGain
    storedAfter = storedBefore - dropAtPeak
    kineticAfter = kinetic0 + peakGain
    _ = kineticAfter
    print("HD1 onset=\(onset) retreat=\(trigger) (t=\(records[trigger].start)s) return=\(back) (t=\(records[back].start)s) events=\(names) \(switchCheck) storedDropAtPeak=\(storedBefore - storedAfter) peakKineticGain=\(gained) switchFrameResiduals(8,16,32 substeps)=\(residuals) controlSlider100=\(control) heightRatioBeforeReturn=\(qBeforeReturn) changesPerSecond=\(2.0 / duration)")
}

/// HD7 readings of one squeeze-retreat release of the retreat disc (P3-H follow-up, Q77), over `window` seconds after
/// the switch frame start: peak mass-centroid speed and per-frame mass-centroid displacement (all frames, and from the
/// third frame on), rise of the highest point above its resting height, rise of the mass centroid over its height at the
/// switch against the natural rise to the resting centroid, the stored excess decay to 10 % (over the resting state, from
/// the committed state before the switch less the removed window potential), the height back to 0.95 of the free height,
/// the hold pieces and the end state.
private struct HoldRelease {
    var trigger = -1
    var qAtTrigger = 0.0
    var peakCentroidSpeed = 0.0
    var maxFrameCentroidStep = 0.0
    var burstSteps: [Double] = []
    var laterPeakSpeed = 0.0
    var laterMaxStep = 0.0
    var apexRise = -Double.infinity
    var centroidRise = -Double.infinity
    var naturalRise = 0.0
    var decayTo10 = Double.nan
    var heightBack95 = Double.nan
    var holdPieces = 0
    var firstHoldPiece = -1
    var lastHoldFrame = -1
    var storedExcess = 0.0
    var restCentroid = Vec2.zero
    var endCentroid = Vec2.zero
    var endSpeed = 0.0
    var holdStart: WorldRetreatHoldState?
    var switchRigid: (velocity: Vec2, angular: Double) = (.zero, 0.0)
    var maxOuter = 0
}

private func freeCentroid(_ state: ParticleState) -> Vec2 {
    var m = 0.0, c = Vec2.zero
    for (i, inv) in state.inverseMasses.enumerated() where inv > 0.0 { m += 1.0 / inv; c += state.positions[i] / inv }
    return c / m
}

private func freeCentroidVelocity(_ state: ParticleState) -> Vec2 {
    var m = 0.0, v = Vec2.zero
    for (i, inv) in state.inverseMasses.enumerated() where inv > 0.0 { m += 1.0 / inv; v += state.velocities[i] / inv }
    return v / m
}

/// The HD7 press: `pressWorld` (window 1 m/s down to `holdBottom`, held past the run) with gravity and the given hold.
private func holdPressWorld(squeeze: Double, holdBottom: Double, hold: WorldRetreatHold?, speed: Double = 1.0, liftAt: Double = 2.0,
                            areaDeficitThreshold: Double? = nil) throws -> World {
    let world = try pressWorld(squeeze: squeeze, holdBottom: holdBottom, speed: speed, liftAt: liftAt)
    var configuration = world.configuration
    configuration.retreat?.hold = hold
    if let areaDeficitThreshold { configuration.retreat?.settings.areaDeficitThreshold = areaDeficitThreshold }
    return try World(bodies: world.bodies.map(\.kernel), configuration: configuration)
}

/// The hold target of a ball touching the ground: V* without its component into the ground (review F3).
private func groundClipped(_ v: Vec2) -> Vec2 { Vec2(x: v.x, y: v.y < 0.0 ? 0.0 : v.y) }

private func holdRelease(squeeze: Double, holdBottom: Double, hold: WorldRetreatHold?, window: Double = 1.2, speed: Double = 1.0, liftAt: Double = 2.0,
                         areaDeficitThreshold: Double? = nil) throws -> HoldRelease {
    var world = try holdPressWorld(squeeze: squeeze, holdBottom: holdBottom, hold: hold, speed: speed, liftAt: liftAt, areaDeficitThreshold: areaDeficitThreshold)
    var out = HoldRelease()
    let restTop = world.bodies[0].kernel.state.positions.map(\.y).max()!
    let restStored = world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
    out.restCentroid = freeCentroid(world.bodies[0].kernel.state)
    var releaseTime = 0.0, releaseCentroid = Vec2.zero
    var frame = 0
    while out.trigger < 0 || world.time - releaseTime < window - 1e-9 {
        if frame >= 480 {
            throw TestFailure.assertion("HD7: slider \(squeeze) must retreat (area deficit \(world.retreat.lastReadings[0].areaDeficit), crowded \(world.retreat.lastReadings[0].crowded))")
        }
        let before = world.bodies[0].kernel.state
        let c0 = freeCentroid(before)
        let x0 = world.bodies.map(\.kernel.state.positions)
        let stored0 = out.trigger < 0 ? world.storedEnergy(positions: x0) : 0.0
        let r = try retreatFrames(&world, frames: 1, gravity: hGravity, label: "HD7 slider \(squeeze)")[0]
        let state = world.bodies[0].kernel.state
        let c1 = freeCentroid(state)
        let holdPieces = r.result.segments.filter { $0.retreatHolds > 0 }.count
        if out.trigger < 0, r.events.contains(where: { eventName($0).hasPrefix("retreat") }) {
            out.trigger = frame
            out.qAtTrigger = r.state.lastSqueeze
            releaseTime = r.start
            releaseCentroid = c0
            out.naturalRise = out.restCentroid.y - c0.y
            out.storedExcess = stored0 + r.result.segments[0].releaseEnergy - restStored
            out.holdStart = world.retreat.holds[0]
            out.switchRigid = WorldRetreatHoldTerm.rigidVelocities(before)
            out.firstHoldPiece = r.result.segments.firstIndex { $0.retreatHolds > 0 } ?? -1
        }
        frame += 1
        guard out.trigger >= 0 else {
            try expect(holdPieces == 0, "HD7: no hold before the retreat")
            continue
        }
        let t = r.start + frameDt - releaseTime
        out.holdPieces += holdPieces
        if holdPieces > 0 { out.lastHoldFrame = frame - 1 - out.trigger }
        out.maxOuter = max(out.maxOuter, r.result.segments.map(\.maximumOuterIterations).max() ?? 0)
        let stored = world.storedEnergy(positions: [state.positions])
        if out.decayTo10.isNaN && stored - restStored <= 0.1 * out.storedExcess { out.decayTo10 = t }
        let height = state.positions.map(\.y).max()! - state.positions.map(\.y).min()!
        if out.heightBack95.isNaN && height >= 0.95 * 0.3 { out.heightBack95 = t }
        let speed = freeCentroidVelocity(state).length, step = (c1 - c0).length
        out.peakCentroidSpeed = max(out.peakCentroidSpeed, speed)
        out.maxFrameCentroidStep = max(out.maxFrameCentroidStep, step)
        if frame - 1 - out.trigger < 2 { out.burstSteps.append(step) } else {
            out.laterPeakSpeed = max(out.laterPeakSpeed, speed)
            out.laterMaxStep = max(out.laterMaxStep, step)
        }
        out.apexRise = max(out.apexRise, state.positions.map(\.y).max()! - restTop)
        out.centroidRise = max(out.centroidRise, c1.y - releaseCentroid.y)
        out.endCentroid = c1
        out.endSpeed = speed
    }
    return out
}

/// Independent closed form of the hold term (HD7 (a)): p, q from the masses and x0 directly, E = w k/(2h)[M|p - V h|^2 +
/// I0 (q - w* h)^2].
private func holdClosedForm(x: [Vec2], x0: [Vec2], inverseMasses: [Double], velocity: Vec2, angular: Double, weight: Double, rate: Double, h: Double) -> Double {
    var mass = 0.0, c0 = Vec2.zero
    for (i, inv) in inverseMasses.enumerated() where inv > 0.0 { mass += 1.0 / inv; c0 += x0[i] / inv }
    c0 = c0 / mass
    var inertia = 0.0
    for (i, inv) in inverseMasses.enumerated() where inv > 0.0 { inertia += (x0[i] - c0).lengthSquared / inv }
    var p = Vec2.zero, q = 0.0
    for (i, inv) in inverseMasses.enumerated() where inv > 0.0 {
        let d = x[i] - x0[i]
        p += d / (inv * mass)
        q += Vec2.cross(x0[i] - c0, d) / (inv * inertia)
    }
    let dp = p - velocity * h, dq = q - angular * h
    return 0.5 * weight * rate / h * (mass * dp.lengthSquared + inertia * dq * dq)
}

/// HD7 (e): area-deficit threshold of the crush release (the pressed disc's deficit at 0.12 m exceeds it).
private let HD7CrushThreshold = 0.05

private func testHD7RigidModeHold() throws {
    // P3-H follow-up (Q77, replacing Q58 item 18): after a squeeze, crush or cover retreat the ball's rigid modes are held
    // at their values at the retreat (rate k, window T, weight 1 - smoothstep(t/T)) and only the deformation recovers.
    let hold = WorldRetreatHold.standard
    var report: [String] = []
    // (a) The term: closed form, exact quadratic model of its three rows, dissipation grad E(x1).(x1 - x0), deformation
    // modes free (a displacement with p = q = 0 leaves E and gives no gradient along it), the weight.
    do {
        let disc = try retreatDisc(center: Vec2(x: 0.03, y: 0.2))
        var state = disc.state
        let x0 = state.positions
        var seed: UInt64 = 7
        func noise() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53) * 2.0 - 1.0
        }
        // Review F5: non-uniform masses (0.5 to 1.5 times the disc's, the centre 3 times), so the translation rows must use
        // m_i / M (uniform shares 1/N would couple them to deformation modes; red control RH33).
        state.inverseMasses = state.inverseMasses.indices.map { state.inverseMasses[$0] / ($0 == x0.count - 1 ? 3.0 : 1.0 + 0.5 * noise()) }
        state.velocities = x0.map { Vec2(x: 0.2 + 0.05 * noise() - 0.6 * ($0.y - 0.2), y: -0.1 + 0.05 * noise() + 0.6 * ($0.x - 0.03)) }
        let rigid = WorldRetreatHoldTerm.rigidVelocities(state)
        let holdState = WorldRetreatHoldState(start: 0.0, velocity: rigid.velocity, angularVelocity: rigid.angular, reason: .squeeze)
        let h = 1.0 / 240.0, weight = 0.7
        guard let term = WorldRetreatHoldTerm(body: 0, state: state, x0: x0, hold: holdState, weight: weight, rate: hold.rate, h: h) else { throw TestFailure.assertion("HD7 (a): no term") }
        let x = x0.map { $0 + Vec2(x: 1e-3 * noise(), y: 1e-3 * noise()) }
        let closed = holdClosedForm(x: x, x0: x0, inverseMasses: state.inverseMasses, velocity: rigid.velocity, angular: rigid.angular, weight: weight, rate: hold.rate, h: h)
        let dofs = x0.indices.map { 2 * $0 }
        let contribution = term.evaluate(positions: x, offset: 0, dofByParticle: dofs)
        try expect(abs(term.energy(x) - closed) <= 1e-12 * closed && abs(contribution.energy - closed) <= 1e-12 * closed && contribution.rows.count == 3,
                   "HD7 (a): energy \(term.energy(x)) / \(contribution.energy) vs closed form \(closed)")
        let gradient = contribution.denseGradient(dofCount: 2 * x0.count)
        let d = x0.map { _ in Vec2(x: 1e-4 * noise(), y: 1e-4 * noise()) }
        let flat = d.flatMap { [$0.x, $0.y] }
        var model = 0.0
        for row in contribution.rows {
            let jd = row.jacobian.reduce(0.0) { $0 + $1.value * flat[$1.dof] }
            model += 0.5 * row.secondDerivative * jd * jd
        }
        let shifted = zip(x, d).map { $0 + $1 }
        let linear = zip(gradient, flat).reduce(0.0) { $0 + $1.0 * $1.1 }
        let quadratic = holdClosedForm(x: shifted, x0: x0, inverseMasses: state.inverseMasses, velocity: rigid.velocity, angular: rigid.angular, weight: weight, rate: hold.rate, h: h) - closed - linear - model
        try expect(abs(quadratic) <= 1e-9 * (abs(linear) + model), "HD7 (a): the rows must be the exact quadratic model: remainder \(quadratic), linear \(linear), model \(model)")
        let delta = zip(x, x0).map { ($0 - $1) }.flatMap { [$0.x, $0.y] }
        let dissipation = zip(gradient, delta).reduce(0.0) { $0 + $1.0 * $1.1 }
        try expect(abs(term.dissipation(x) - dissipation) <= 1e-10 * abs(dissipation), "HD7 (a): dissipation \(term.dissipation(x)) vs grad E . dx \(dissipation)")
        // A deformation: the displacement minus its mass-weighted translation and linearized rotation (p = q = 0).
        let modes = term.modes { x0[$0] + d[$0] }
        let m = term.shares
        var deformation = d
        let c0 = freeCentroid(state)
        for entry in m { deformation[entry.particle] = d[entry.particle] - modes.p - (x0[entry.particle] - c0).perpendicularCCW * modes.q }
        let free = term.modes { x0[$0] + deformation[$0] }
        let along = zip(gradient, deformation.flatMap { [$0.x, $0.y] }).reduce(0.0) { $0 + $1.0 * $1.1 }
        let base = term.energy(x)
        let moved = term.energy(zip(x, deformation).map { $0 + $1 })
        try expect(free.p.length <= 1e-15 && abs(free.q) <= 1e-12 && abs(moved - base) <= 1e-12 * base && abs(along) <= 1e-9 * abs(linear),
                   "HD7 (a): deformation modes must be free: p \(free.p) q \(free.q) dE \(moved - base) grad . d \(along)")
        let weights = [0.0, 0.25, 0.5, 0.75, 1.0, 1.2].map { hold.weight(elapsed: $0 * hold.duration) }
        try expect(weights[0] == 1.0 && abs(weights[2] - 0.5) <= 1e-15 && weights[4] == 0.0 && weights[5] == 0.0 && weights[1] > weights[2] && weights[2] > weights[3]
                   && abs(hold.weight(elapsed: 1e-6) - 1.0) <= 1e-10 && hold.weight(elapsed: hold.duration - 1e-6) <= 1e-10,
                   "HD7 (a): weight 1 - smoothstep(t/T): \(weights)")
        report.append("(a) closedForm=\(closed) quadraticRemainder=\(quadratic) deformationDE=\(moved - base) weights=\(weights)")
    }
    // (b) Squeeze releases at sliders 20, 50, 80 (q about 0.3, 0.6, 0.83), gravity, the window held on: with the hold the
    // disc recovers on the ground and stays; without it (the P3-H control) it is thrown up.
    var stationaryHeight95 = Double.nan
    for (slider, bottom) in [(20.0, 0.21), (50.0, 0.12), (80.0, 0.05)] {
        let on = try holdRelease(squeeze: slider, holdBottom: bottom, hold: hold)
        if slider == 50.0 { stationaryHeight95 = on.heightBack95 }
        let off = try holdRelease(squeeze: slider, holdBottom: bottom, hold: nil)
        try expect(on.trigger == off.trigger && on.trigger >= 0, "HD7 slider \(slider): the hold must not change the retreat frame: \(on.trigger) vs \(off.trigger)")
        // The hold starts at the switch frame's first piece with the committed rigid velocities, lasts T and ends.
        let start = on.holdStart
        try expect(start != nil && start!.velocity == groundClipped(on.switchRigid.velocity) && start!.angularVelocity == on.switchRigid.angular && on.firstHoldPiece == 0 && start!.reason == .squeeze,
                   "HD7 slider \(slider): hold start \(String(describing: start)), rigid velocities at the switch \(on.switchRigid), first hold piece \(on.firstHoldPiece)")
        let expectedFrames = framesToReach(hold.duration)
        try expect(abs(on.lastHoldFrame - expectedFrames) <= 1 && off.holdPieces == 0, "HD7 slider \(slider): the hold must end after T: last hold frame \(on.lastHoldFrame), expected \(expectedFrames)")
        // No throw: the top does not rise over its resting height, the centroid only rises to its resting height, and the
        // disc ends at rest where it was (the centroid within 5 mm of its rest, slower than 0.05 m/s).
        try expect(on.apexRise <= 0.005 && on.centroidRise <= on.naturalRise + 0.005, "HD7 slider \(slider): apex rise \(on.apexRise) m (<= 5 mm), centroid rise \(on.centroidRise) m vs natural \(on.naturalRise) m")
        try expect((on.endCentroid - on.restCentroid).length <= 0.006 && on.endSpeed <= 0.05, "HD7 slider \(slider): end centroid \(on.endCentroid) vs rest \(on.restCentroid), speed \(on.endSpeed)")
        // Speed and per-frame displacement: from the third frame after the switch at most 1.5 m/s and 5 mm; the first two
        // frames carry the squashed disc's own re-expansion off the ground (its bottom cannot move, so the mass centroid
        // follows the top), which the hold cuts to at most 0.8 of the control's.
        try expect(on.laterPeakSpeed <= 1.5 && on.laterMaxStep <= 0.005, "HD7 slider \(slider): after the burst peak speed \(on.laterPeakSpeed) m/s (<= 1.5), frame step \(on.laterMaxStep) m (<= 5 mm)")
        try expect(zip(on.burstSteps, off.burstSteps).allSatisfy { $0.0 <= 0.8 * $0.1 } || on.burstSteps.allSatisfy { $0 <= 0.005 },
                   "HD7 slider \(slider): burst steps \(on.burstSteps) must be at most 0.8 of the control's \(off.burstSteps) (or within 5 mm)")
        // The control reproduces the P3-H release: the disc is thrown over its resting height.
        try expect(off.apexRise >= 0.02 && off.peakCentroidSpeed >= 1.0, "HD7 slider \(slider): the control without hold must still be thrown: apex \(off.apexRise), peak \(off.peakCentroidSpeed)")
        try expect(on.maxOuter <= 64, "HD7 slider \(slider): outer iterations \(on.maxOuter)")
        report.append(String(format: "s%.0f q=%.3f | hold: peak=%.3fm/s maxStep=%.2fmm burst=[%@]mm later(peak=%.3f step=%.2fmm) apex=%.2fmm rise=%.1fmm natural=%.1fmm decay10=%.4fs height95=%.4fs end=(%.4f,%.4f) endSpeed=%.4f holdPieces=%d maxOuter=%d | off: peak=%.3f maxStep=%.2fmm apex=%.1fmm decay10=%.4fs height95=%.4fs | recovery ratio height95 %.2f",
                             slider, on.qAtTrigger, on.peakCentroidSpeed, 1000 * on.maxFrameCentroidStep, on.burstSteps.map { String(format: "%.2f", 1000 * $0) }.joined(separator: ","), on.laterPeakSpeed, 1000 * on.laterMaxStep,
                             1000 * on.apexRise, 1000 * on.centroidRise, 1000 * on.naturalRise, on.decayTo10, on.heightBack95, on.endCentroid.x, on.endCentroid.y, on.endSpeed, on.holdPieces, on.maxOuter,
                             off.peakCentroidSpeed, 1000 * off.maxFrameCentroidStep, 1000 * off.apexRise, off.decayTo10, off.heightBack95, on.heightBack95 / off.heightBack95))
    }
    // (c) Ledger: slider 50 from the switch frame over 0.1 s at 8, 16, 32 and 64 substeps. The residual is the implicit
    // Euler numerical dissipation of the release (as in HD1 H3, pre-asymptotic): it must shrink with every doubling and
    // approach first order (r(32)/r(64) in [1.5, 2.5]); the hold's dissipation row converges (successive differences
    // shrink, the last ratio >= 1.5). Leaving the row out makes the residual grow with the substeps, booking it twice
    // makes it shrink by about 1.1 per doubling.
    var rows: [Double] = [], residuals: [Double] = [], material: [Double] = []
    let trigger = try holdRelease(squeeze: 50, holdBottom: 0.12, hold: hold, window: frameDt).trigger
    for substeps in [8, 16, 32, 64] {
        var world = try holdPressWorld(squeeze: 50, holdBottom: 0.12, hold: hold)
        for _ in 0..<trigger { _ = world.step(dt: frameDt, substeps: 2, gravity: hGravity) }
        world.setDiagnostics(.all)
        let run = try unifiedLedgerRun(&world, frames: trigger...(trigger + 11), substeps: substeps, gravity: hGravity) { _, _ in }
        rows.append(run.rows["retreatHoldDissipation"] ?? .nan)
        residuals.append(run.residual)
        material.append(run.rows["materialDissipation"] ?? .nan)
    }
    let differences = (1..<rows.count).map { abs(rows[$0] - rows[$0 - 1]) }
    try expect(rows.allSatisfy { $0 > 0.0 } && differences[1] < differences[0] && differences[2] < differences[1] && differences[1] / differences[2] >= 1.5,
               "HD7 (c): the hold dissipation must converge with the substeps: \(rows)")
    try expect((1..<residuals.count).allSatisfy { abs(residuals[$0]) < abs(residuals[$0 - 1]) } && residuals[2] / residuals[3] >= 1.5 && residuals[2] / residuals[3] <= 2.5,
               "HD7 (c): the residual \(residuals) must shrink toward first order (hold row \(rows))")
    report.append("(c) holdDissipation(8,16,32,64)=\(rows) residual=\(residuals) materialDissipation=\(material)")
    // (d) Motion state kept: a disc drifting at 0.3 m/s and spinning at 2 rad/s in zero gravity, covered by an inserted
    // window that moves with it, cover-retreats at 0.6 s; over the 0.1 s after the switch its rigid velocities stay at
    // their values at the retreat (hold target), not at zero.
    do {
        let v = Vec2(x: 0.3, y: 0.0), spin = 2.0
        var disc = try retreatDisc()
        disc.state.velocities = disc.state.positions.map { v + $0.perpendicularCCW * spin }
        var world = try World(bodies: [disc], configuration: retreatConfiguration())
        let covered = WindowRectangle(left: -0.4, right: 0.4, bottom: -0.4, top: 0.4)
        _ = try world.insertWindow(pathWindow([(0.0, covered), (3.0, translatedRectangle(covered, v * 3.0))]))
        var trigger = -1, rigid0: (velocity: Vec2, angular: Double) = (.zero, 0.0)
        var worstV = 0.0, worstW = 0.0
        for frame in 0..<100 {
            let before = world.bodies[0].kernel.state
            let r = try retreatFrames(&world, frames: 1, label: "HD7 (d)")[0]
            if trigger < 0, r.events.contains(where: { eventName($0) == "retreat(0,behind,cover,[0])" }) { trigger = frame; rigid0 = WorldRetreatHoldTerm.rigidVelocities(before) }
            if trigger >= 0 && frame > trigger && frame <= trigger + 12 {
                let now = WorldRetreatHoldTerm.rigidVelocities(world.bodies[0].kernel.state)
                worstV = max(worstV, (now.velocity - rigid0.velocity).length)
                worstW = max(worstW, abs(now.angular - rigid0.angular))
            }
        }
        try expect(trigger == framesToReach(P3RetreatTiming.crowdDelay) && world.retreat.holds[0]?.reason == .cover, "HD7 (d): cover retreat at 0.6 s with a hold: \(trigger)")
        try expect(rigid0.velocity.length >= 0.25 && abs(rigid0.angular) >= 1.5 && worstV <= 0.01 * rigid0.velocity.length && worstW <= 0.01 * abs(rigid0.angular),
                   "HD7 (d): rigid velocities at the retreat \(rigid0) must be kept: worst |dV| \(worstV), |dw| \(worstW)")
        report.append("(d) coverRetreat=\(trigger) rigidAtRetreat=(\(rigid0.velocity.x),\(rigid0.velocity.y)) w=\(rigid0.angular) worstDV=\(worstV) worstDW=\(worstW)")
    }
    // (e) Crush retreat (review F4): slider 100 (no squeeze retreat), the area-deficit threshold at CRUSH, the window
    // pressing the disc to 0.12 m until 6 s: the deficit lasts crushDelay, the crush retreat starts the hold at the switch
    // frame's first piece and the disc stays on the ground; the control without the hold is thrown (red control RH32).
    do {
        let threshold = HD7CrushThreshold
        let on = try holdRelease(squeeze: 100, holdBottom: 0.12, hold: hold, window: 0.6, liftAt: 6.0, areaDeficitThreshold: threshold)
        let off = try holdRelease(squeeze: 100, holdBottom: 0.12, hold: nil, window: 0.6, liftAt: 6.0, areaDeficitThreshold: threshold)
        let start = on.holdStart
        try expect(on.trigger == off.trigger && Double(on.trigger) * frameDt >= P3RetreatTiming.crushDelay && start?.reason == .crush && on.firstHoldPiece == 0
                   && start!.velocity == groundClipped(on.switchRigid.velocity),
                   "HD7 (e): crush retreat after crushDelay with a hold: frames \(on.trigger) / \(off.trigger), hold \(String(describing: start)), first hold piece \(on.firstHoldPiece)")
        try expect(on.apexRise <= 0.005 && on.centroidRise <= on.naturalRise + 0.005 && off.apexRise >= 0.02,
                   "HD7 (e): crush release apex \(on.apexRise) m (<= 5 mm), centroid rise \(on.centroidRise) vs natural \(on.naturalRise); control apex \(off.apexRise) (>= 20 mm)")
        report.append(String(format: "(e) crush threshold=%.3f retreatFrame=%d hold: apex=%.2fmm rise=%.1fmm natural=%.1fmm peak=%.3fm/s height95=%.4fs | off: apex=%.1fmm peak=%.3f",
                             threshold, on.trigger, 1000 * on.apexRise, 1000 * on.centroidRise, 1000 * on.naturalRise, on.peakCentroidSpeed, on.heightBack95, 1000 * off.apexRise, off.peakCentroidSpeed))
    }
    // (f) Moving window (review F3): slider 50, the window still descending at 0.2 m/s at the retreat (down to 0.05 m):
    // V* points into the ground; the hold keeps only its component away from the ground (the target's y is 0), so the
    // release recovers about as fast as with the window held still (height 0.95 within 1.25 times (b)'s slider 50) and is
    // not thrown (red control RH34).
    do {
        let on = try holdRelease(squeeze: 50, holdBottom: 0.05, hold: hold, speed: 0.2)
        let start = on.holdStart
        try expect(on.switchRigid.velocity.y <= -0.05 && start != nil && start!.velocity == groundClipped(on.switchRigid.velocity),
                   "HD7 (f): V* into the ground at the retreat \(on.switchRigid.velocity) must be clipped: hold \(String(describing: start))")
        try expect(on.apexRise <= 0.005 && on.heightBack95 <= 1.25 * stationaryHeight95 && (on.endCentroid - on.restCentroid).length <= 0.006 && on.endSpeed <= 0.05,
                   "HD7 (f): apex \(on.apexRise) m, height 0.95 after \(on.heightBack95) s vs \(stationaryHeight95) s held still, end \(on.endCentroid) vs rest \(on.restCentroid) at \(on.endSpeed) m/s")
        report.append(String(format: "(f) V*=(%.4f,%.4f) target=(%.4f,%.4f) apex=%.2fmm height95=%.4fs (still %.4fs) end=(%.4f,%.4f) endSpeed=%.4f",
                             on.switchRigid.velocity.x, on.switchRigid.velocity.y, start!.velocity.x, start!.velocity.y, 1000 * on.apexRise, on.heightBack95, stationaryHeight95,
                             on.endCentroid.x, on.endCentroid.y, on.endSpeed))
    }
    print("HD7 k=\(hold.rate)/s T=\(hold.duration)s fade=\(hold.fadeShare) " + report.joined(separator: " | "))
}

// MARK: HD8 round hold (review F1)

/// The round of the hold dynamics runner (phase3-p3h-hold-2026-09-25/dynamics/HoldDynamicsMain.swift, hd1-<s>): 271 face
/// construction, the 1.x inertial mass, air drag, fill 0.5, resting 2h above the ground, friction at the product defaults,
/// the window 0.8 m wide from 2 mm above it down at 0.3 m/s to leave (1 - q) H (q = s/100 + 0.15), held until 2 s.
/// Returns the retreat frame, the rise of the outline's top over the resting top and the mass centroid `after` seconds
/// after the retreat, the initial mass centroid and the time the height ratio is back at 0.95.
private func roundHoldRelease(slider: Double, hold: WorldRetreatHold?, after: Double = 1.5) throws
    -> (trigger: Int, apexRise: Double, endCentroid: Vec2, startCentroid: Vec2, heightBack95: Double, holdPieces: Int) {
    let asset = try loadAsset("round")
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: Paths.prototype.appendingPathComponent("world-contact-phase2-2026-09-23/mass/round-standard-mass.json"))) as! [String: Any]
    func value(_ key: String) -> Double { (json[key] as! NSNumber).doubleValue }
    let inertial = value("inertial_mass_kg"), ratio = value("weight_to_inertia_ratio")
    let airDrag = 0.5 * value("default_air_density_kg_m3") * 0.47 * value("normal_net_area_m2")
    let base = asset.makeMaterialState(frame: .normal).positions
    let outer = asset.rings[0].indices
    let lower = Vec2(x: outer.map { base[$0].x }.min()!, y: outer.map { base[$0].y }.min()!)
    let upper = Vec2(x: outer.map { base[$0].x }.max()!, y: outer.map { base[$0].y }.max()!)
    let H = upper.y - lower.y
    let resting = Vec2(x: -0.5 * (lower.x + upper.x), y: 2.0 * hContact - lower.y)
    var kernel = try assetKernel(asset, positions: base.map { $0 + resting }, totalMass: inertial, airDrag: airDrag)
    kernel.setFill(0.5)
    let top = H + 2.0 * hContact, q = min(slider / 100.0 + 0.15, 0.9)
    let start = WindowRectangle(left: -0.4, right: 0.4, bottom: top + 0.002, top: top + 0.502)
    let held = translatedRectangle(start, Vec2(x: 0.0, y: (1.0 - q) * H - start.bottom))
    let lifted = translatedRectangle(start, Vec2(x: 0.0, y: 0.6))
    var configuration = WorldConfiguration()
    configuration.ground = Ground(y: 0.0)
    configuration.windows = [pathWindow([(0.0, start), ((start.bottom - held.bottom) / 0.3, held), (2.0, held), (2.0 + (lifted.bottom - held.bottom) / 0.3, lifted)])]
    configuration.balloonFriction = FrictionCoefficient.mu(slider: 80.0)
    configuration.windowFriction = FrictionCoefficient.mu(slider: 60.0)
    configuration.windowSeparation = true
    configuration.separationDrive = .standard
    configuration.retreat = WorldRetreatConfiguration(settings: P3RetreatSettings(maxSqueezeSlider: slider), seed: 0x5EED_2026, hold: hold)
    configuration.diagnostics.ledger = false
    var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [ratio])
    let restTop = world.bodies[0].kernel.state.positions.map(\.y).max()!
    let startCentroid = freeCentroid(world.bodies[0].kernel.state)
    var trigger = -1, triggerTime = 0.0, apex = -Double.infinity, height95 = Double.nan, pieces = 0
    var frame = 0
    while trigger < 0 || world.time - triggerTime < after - 1e-9 {
        try expect(frame < 300, "HD8 slider \(slider): the round must retreat")
        let t0 = world.time
        let r = try retreatFrames(&world, frames: 1, gravity: hGravity, label: "HD8 slider \(slider)")[0]
        if trigger < 0, r.events.contains(where: { eventName($0).hasPrefix("retreat") }) { trigger = frame; triggerTime = t0 }
        frame += 1
        guard trigger >= 0 else { continue }
        let state = world.bodies[0].kernel.state
        pieces += r.result.segments.filter { $0.retreatHolds > 0 }.count
        apex = max(apex, outer.map { state.positions[$0].y }.max()! - restTop)
        let outline = outer.map { state.positions[$0].y }, free = world.retreatFreeShape(body: 0)
        if height95.isNaN && (outline.max()! - outline.min()!) / (free.map(\.y).max()! - free.map(\.y).min()!) >= 0.95 { height95 = world.time - triggerTime }
    }
    return (trigger, apex, freeCentroid(world.bodies[0].kernel.state), startCentroid, height95, pieces)
}

private func testHD8RoundHold() throws {
    // Review F1: the hold's k and T rest on the round (light and buoyant, effective gravity about 1.4 m/s^2): the disc of
    // HD7 passes with T = 0.3 s or k = 2000/s, but the round is then thrown after the fade. The
    // dynamics runner's hd1-50 with the standard hold: over the 1.5 s after the squeeze retreat the top rises at most
    // 15 mm over its resting height (2.4 mm; 73 and 334 mm with T = 0.3 s at k = 250 and 2000/s) and the mass centroid
    // ends within 30 mm above its start (red controls RH30, RH31).
    let hold = WorldRetreatHold.standard
    let on = try roundHoldRelease(slider: 50, hold: hold)
    try expect(on.trigger >= 0 && on.holdPieces > 0, "HD8: squeeze retreat with the hold: frame \(on.trigger), hold pieces \(on.holdPieces)")
    try expect(on.apexRise <= 0.015 && on.endCentroid.y - on.startCentroid.y <= 0.03,
               "HD8: the round must not be thrown: apex rise \(on.apexRise) m (<= 15 mm), end centroid \(on.endCentroid) vs start \(on.startCentroid) (<= 30 mm above)")
    print(String(format: "HD8 k=%.1f/s T=%.2fs fade=%.2f round hd1-50: retreatFrame=%d apexRise=%.2fmm endCentroid=(%.4f,%.4f) startCentroid=(%.4f,%.4f) height95=%.4fs holdPieces=%d",
                 hold.rate, hold.duration, hold.fadeShare, on.trigger, 1000 * on.apexRise, on.endCentroid.x, on.endCentroid.y, on.startCentroid.x, on.startCentroid.y, on.heightBack95, on.holdPieces))
}

private let HD2Edge = -0.05

private func testHD2NoRetreatAtSlider100() throws {
    // Design HD2: slider 100 with gravity and window friction (mu_w of slider 60; the ground shares it), the window's right
    // edge 50 mm left of the disc's centre, moving down at 0.3 m/s so that its corner presses the disc obliquely: the disc
    // is squeezed (q >= 0.1 read from the outline), slides out to the right along the window and recovers; no retreat, no
    // failed piece.
    var world = try pressWorld(squeeze: 100, holdBottom: 0.05, speed: 0.3, liftAt: 2.0, left: -0.65, right: HD2Edge, windowFriction: FrictionCoefficient.mu(slider: 60.0))
    let records = try retreatFrames(&world, frames: 180, gravity: hGravity, label: "HD2")
    try expect(records.allSatisfy { $0.events.isEmpty && $0.layers == [.normal] }, "HD2: slider 100 must never retreat")
    let x = world.bodies[0].kernel.state.positions
    let centroid = x.reduce(Vec2.zero, +) / Double(x.count)
    // Slider 100 does not evaluate q (P3-M), so the squeeze is read here: 1 - height / free height.
    let squeezes = records.map { 1.0 - P3RetreatController.projectedWidth($0.readings.boundary, along: Vec2(x: 0, y: 1)) / P3RetreatController.projectedWidth($0.readings.freeShape, along: Vec2(x: 0, y: 1)) }
    let maxQ = squeezes.max()!, endQ = squeezes.last!
    try expect(maxQ >= 0.1 && centroid.x > HD2Edge + 0.1 && endQ < 0.05, "HD2: the disc must be squeezed (max \(maxQ)), slide out to the right of the window edge (centroid \(centroid)) and recover (end squeeze \(endQ))")
    // P3-H follow-up: the slide needs no split (its friction pieces converge on the rounding floor of solveIsland once;
    // without that convergence the piece stalls and splits, red control RA21).
    let splits = records.reduce(0) { $0 + $1.result.splits }
    try expect(splits == 0, "HD2: the slide must commit every piece unsplit: \(splits) splits")
    print("HD2 frames=180 retreats=0 splits=\(records.reduce(0) { $0 + $1.result.splits }) maxSqueeze=\(maxQ) endSqueeze=\(endQ) endCentroid=(\(centroid.x),\(centroid.y))")
}

private func testHD3SliderZero() throws {
    // Design HD3: slider 0, the window stops at a light touch (q about 0.03): the first opposed contact held 0.16 s retreats.
    var world = try pressWorld(squeeze: 0, holdBottom: 0.29, liftAt: 2.0)
    let records = try retreatFrames(&world, frames: 60, label: "HD3")
    func opposed(_ r: P3RetreatReadings) -> Bool {
        let c = r.contacts.filter { $0.force.length > 1e-4 }
        return c.contains { a in a.source != .wall && c.contains { b in Vec2.dot(a.force / a.force.length, b.force / b.force.length) < -0.55 } }
    }
    // The window's 1 m/s impact bounces the disc once, so the leaky integral restarts: the retreat comes 0.16 s after the
    // start of the opposed run that ends at it, and the integral has decayed to 0 before that run.
    guard let trigger = firstFrame(records, "retreat") else { throw TestFailure.assertion("HD3: slider 0 must retreat") }
    var onset = trigger
    while onset > 0 && opposed(records[onset - 1].readings) { onset -= 1 }
    let first = records.firstIndex { opposed($0.readings) }!
    try expect(trigger == onset + framesToReach(P3RetreatTiming.squeezeDelay) && (onset == 0 || records[onset - 1].state.compressionDuration == 0.0),
               "HD3: retreat \(trigger) must be 0.16 s after the opposed run starting at \(onset) (first opposed contact \(first))")
    print("HD3 firstOpposed=\(first) opposedRunStart=\(onset) retreat=\(trigger) qAtTrigger=\(records[trigger].state.lastSqueeze)")
}

private func testHD4NarrowSlit() throws {
    // Design HD4 and HX1: two full-height windows close from both sides until the disc squeezes (q >= 0.5 for 0.16 s:
    // squeeze retreat behind with both windows as blockers), then open to a slit of 0.5, 0.7, 0.9 or 1.2 times the disc
    // width and hold. 0.5 and 0.7 are held back by the overlap ratio, 0.9 only by the free span (on by default in 2.x);
    // 1.2 returns, and in the 0.5 s after the return its de-rigidified deformation stays under 5 mm.
    var summary: [String] = []
    for factor in [0.5, 0.7, 0.9, 1.2] {
        let disc = try retreatDisc()
        let half = 0.5 * factor * 0.3
        let leftStart = WindowRectangle(left: -1.0, right: -0.152, bottom: -0.5, top: 0.5), rightStart = WindowRectangle(left: 0.152, right: 1.0, bottom: -0.5, top: 0.5)
        let close = 0.152 - 0.065, open = half - 0.065
        let left = pathWindow([(0.0, leftStart), (close, translatedRectangle(leftStart, Vec2(x: close, y: 0))), (0.35, translatedRectangle(leftStart, Vec2(x: close, y: 0))),
                               (0.35 + abs(open), translatedRectangle(leftStart, Vec2(x: close - open, y: 0)))])
        let right = pathWindow([(0.0, rightStart), (close, translatedRectangle(rightStart, Vec2(x: -close, y: 0))), (0.35, translatedRectangle(rightStart, Vec2(x: -close, y: 0))),
                                (0.35 + abs(open), translatedRectangle(rightStart, Vec2(x: open - close, y: 0)))])
        var world = try World(bodies: [disc], configuration: retreatConfiguration(windows: [left, right]))
        let rest = disc.reference.restPositions
        var records: [RetreatFrame] = []
        var deRigid: [Double] = []
        for frame in 0..<150 {
            records.append(try retreatFrames(&world, frames: 1, label: "HD4 \(factor) \(frame)")[0])
            deRigid.append(deRigidMaximum(world.bodies[0].kernel.state.positions, rest, inverseMasses: world.bodies[0].kernel.state.inverseMasses))
        }
        let names = records.flatMap { $0.events.map(eventName) }
        try expect(names.first == "retreat(0,behind,squeeze,[0, 1])", "HD4 \(factor): squeeze retreat with both blockers: \(names)")
        let r = records.last!.readings
        let box = P3RetreatRect.bounding(r.boundary)
        let overlap = P3RetreatController.overlapRatio(r.windows, box: box) { _ in true }
        let span = P3RetreatController.freeSpanWidth(r.windows, zone: box.expanded(by: P3RetreatTiming.safetyMargin), minVerticalOverlap: 0.5) { _ in true }
        let returned = firstFrame(records, "return")
        if factor < 1.0 {
            try expect(returned == nil && world.layers == [.back], "HD4 \(factor): must stay behind a slit narrower than the disc: \(names)")
            if factor == 0.9 { try expect(overlap <= 0.30 && span < 0.3, "HD4 0.9: only the free span may hold it back: overlap \(overlap), span \(span)") }
        } else {
            guard let at = returned, at + 60 <= records.count else { throw TestFailure.assertion("HD4 1.2: must return with 0.5 s left: \(names)") }
            let worst = deRigid[at..<(at + 60)].max()!
            try expect(worst <= 0.005 && world.layers == [.normal], "HD4 1.2: de-rigidified deformation \(worst) m in the 0.5 s after the return")
            summary.append("1.2: return=\(at) (t=\(records[at].start)s) deRigidAfter=\(worst)")
        }
        summary.append("\(factor): events=\(names) endOverlap=\(overlap) endFreeSpan=\(span)")
    }
    print("HD4 " + summary.joined(separator: " | "))
}

/// Window over the right part of the retreat disc at the origin whose overlap with it is `fraction` of the disc's area.
private func coveringWindow(_ disc: Kernel, fraction: Double) -> WindowRectangle {
    let area = Geometry.netArea(positions: disc.state.positions, rings: disc.reference.rings)
    var lower = -0.2, upper = 0.2
    for _ in 0..<80 {
        let middle = 0.5 * (lower + upper)
        let rect = [Vec2(x: middle, y: -0.5), Vec2(x: 1.0, y: -0.5), Vec2(x: 1.0, y: 0.5), Vec2(x: middle, y: 0.5)]
        let n = disc.state.positions.count
        let overlap = PolygonOverlapMath.overlap(positions: disc.state.positions + rect, first: disc.reference.rings, second: [Ring(indices: Array(n..<(n + 4)), role: .outer)]).area
        if overlap > fraction * area { lower = middle } else { upper = middle }
    }
    return WindowRectangle(left: 0.5 * (lower + upper), right: 1.0, bottom: -0.5, top: 0.5)
}

private func testHD5WindowSeparationPushesOut() throws {
    // Design HD5: a window without motion history is inserted over 40 % of the disc (deferred); E_sep of the deferred
    // window pair pushes the disc out within 1 s (vertex speed < 1 m/s), then the pair is admitted. Precondition:
    // E_sep(x0) <= M (1 m/s)^2 / 2. No cover retreat (coverage < 0.9).
    let disc = try retreatDisc()
    var world = try World(bodies: [disc], configuration: retreatConfiguration())
    let rect = coveringWindow(disc, fraction: 0.4)
    _ = try world.insertWindow(KinematicWindow(radius: 0.002, keyframes: [WindowKeyframe(time: 0.0, rectangle: rect)]))
    let e0 = world.separationEnergy(positions: world.bodies.map(\.kernel.state.positions))
    let mass = disc.state.inverseMasses.reduce(0.0) { $0 + 1.0 / $1 }
    try expect(world.pairState(body: 0, external: 0) == .deferred && e0 > 0.0 && e0 <= 0.5 * mass, "HD5 precondition: E_sep(x0) \(e0) J <= \(0.5 * mass) J, pair \(world.pairState(body: 0, external: 0))")
    var admittedAt: Int?
    var speed = 0.0
    var booked = 0.0
    for frame in 0..<120 {
        let records = try retreatFrames(&world, frames: 1, label: "HD5 \(frame)")
        let r = records[0]
        try expect(r.events.isEmpty, "HD5: no retreat: \(r.events.map(eventName))")
        if frame == 0 { booked = r.result.segments[0].separationAdmission }
        speed = max(speed, maxVertexSpeed(world))
        if admittedAt == nil && world.pairState(body: 0, external: 0) == .admitted { admittedAt = frame }
        if let at = admittedAt, frame > at + 12 { break }
    }
    guard let at = admittedAt else { throw TestFailure.assertion("HD5: E_sep must push the disc out within 1 s") }
    try expect(abs(booked - e0) <= 1e-12 * e0 && speed < 1.0, "HD5: separationAdmission \(booked) must be E_sep(x0) \(e0); max vertex speed \(speed)")
    print("HD5 E_sep0=\(e0) bound=\(0.5 * mass) admittedAtFrame=\(at) (t=\(Double(at + 1) * frameDt)s) maxVertexSpeed=\(speed)")
}

private func testHD6CoverRetreatQ64() throws {
    // Design HD6 with HX2 (Q64): a window inserted over the whole disc (coverage 1, the disc not squeezed) holds; after
    // 0.6 s the disc cover-retreats (1.x would not: it also needs q >= the squeeze threshold). The disc returns at the first
    // frame after the 0.35 s dwell whose coverage is under max(0.9 - 0.15, 0.45): (a) the window leaves at 2 m/s from
    // 0.62 s, so the coverage falls under that line before the dwell ends and the dwell decides the frame; (b) it leaves at
    // 1 m/s from 0.7 s, so the coverage decides it and the disc returns while the window still overlaps it: the window
    // pair is deferred at the return and E_sep pushes the disc out before it is admitted.
    var summary: [String] = []
    for (label, leave, speed) in [("a", 0.62, 2.0), ("b", 0.7, 1.0)] {
        let disc = try retreatDisc()
        var world = try World(bodies: [disc], configuration: retreatConfiguration())
        let covered = WindowRectangle(left: -0.4, right: 0.4, bottom: -0.4, top: 0.4)
        _ = try world.insertWindow(pathWindow([(0.0, covered), (leave, covered), (leave + 1.0 / speed, translatedRectangle(covered, Vec2(x: 1.0, y: 0.0)))]))
        let records = try retreatFrames(&world, frames: 180, label: "HD6 (\(label))")
        let names = records.flatMap { $0.events.map(eventName) }
        let trigger = firstFrame(records, "retreat"), back = firstFrame(records, "return")
        try expect(names.count == 2 && names[0] == "retreat(0,behind,cover,[0])" && names[1] == "return(0,cover)", "HD6 (\(label)): one cover retreat and one return: \(names)")
        try expect(trigger == framesToReach(P3RetreatTiming.crowdDelay), "HD6 (\(label)): the cover retreat must come after 0.6 s: \(String(describing: trigger))")
        let r = records[trigger!].readings
        let worst = max(1.0 - P3RetreatController.projectedWidth(r.boundary, along: Vec2(x: 1, y: 0)) / P3RetreatController.projectedWidth(r.freeShape, along: Vec2(x: 1, y: 0)),
                        1.0 - P3RetreatController.projectedWidth(r.boundary, along: Vec2(x: 0, y: 1)) / P3RetreatController.projectedWidth(r.freeShape, along: Vec2(x: 0, y: 1)))
        try expect(r.coverage >= 0.9 && worst < 0.5, "HX2 (\(label)): covered \(r.coverage) but not squeezed (worst axis squeeze \(worst) < 0.5), which 1.x would not retreat")
        var dwell = 0.0
        var expected: Int?
        for k in (trigger! + 1)..<records.count {
            dwell += frameDt
            if dwell >= P3RetreatTiming.minimumDwell && records[k].readings.coverage < max(0.9 - 0.15, 0.45) { expected = k; break }
        }
        let line = records.indices.first { $0 > trigger! && records[$0].readings.coverage < max(0.9 - 0.15, 0.45) }
        try expect(back == expected && line != nil, "HD6 (\(label)): return at \(String(describing: back)), expected \(String(describing: expected))")
        let returnPiece = records[back!].result.segments[0].pairTransitions.filter { $0.pair == .external(body: 0, external: 0) }
        if label == "a" {
            try expect(line! < expected!, "HD6 (a): the dwell must decide the return: coverage under the line from \(line!), return \(expected!)")
        } else {
            let admittedAt = records.indices.first { $0 > back! && records[$0].result.segments.contains { $0.pairTransitions.contains { $0.pair == .external(body: 0, external: 0) && $0.to == .admitted } } }
            try expect(line! == expected! && returnPiece.map(\.to) == [.deferred] && returnPiece[0].block != nil && admittedAt != nil,
                       "HD6 (b): the coverage decides the return, the overlapping window pair is deferred then and admitted later: \(returnPiece), admitted \(String(describing: admittedAt))")
        }
        summary.append("(\(label)) retreat=\(trigger!) (t=\(records[trigger!].start)s) coverageAtTrigger=\(r.coverage) worstAxisSqueeze=\(worst) coverageLine=\(line!) return=\(back!) (t=\(records[back!].start)s) coverageAtReturn=\(records[back!].readings.coverage) returnTransition=\(returnPiece.map { "\($0.from)->\($0.to)" }) endPair=\(world.pairState(body: 0, external: 0)) endLayer=\(world.layers.map { "\($0)" })")
    }
    // (c) Review H2: the cover retreat moves the deferred window pair to excluded and books separationRelease = -E_sep(x0)
    // (1e-12 relative); with the ledger on over frames 60-80 (the retreat at frame 71) the residual shrinks with the
    // substeps and stays under 1e-3 E_sep(x0), so an unbooked or doubly booked E_sep shows.
    func coveredWorld() throws -> World {
        var world = try World(bodies: [try retreatDisc()], configuration: retreatConfiguration())
        let covered = WindowRectangle(left: -0.4, right: 0.4, bottom: -0.4, top: 0.4)
        _ = try world.insertWindow(pathWindow([(0.0, covered), (0.62, covered), (0.62 + 0.5, translatedRectangle(covered, Vec2(x: 1.0, y: 0.0)))]))
        return world
    }
    let trigger = framesToReach(P3RetreatTiming.crowdDelay)
    var world = try coveredWorld()
    _ = try retreatFrames(&world, frames: trigger, label: "HD6 (c)")
    let before = world, x0 = world.bodies.map(\.kernel.state.positions)
    let r = try retreatFrames(&world, frames: 1, label: "HD6 (c)")[0]
    let separation = before.windowSeparationEnergy(body: 0, external: 0, positions: x0, frames: before.committedExternal)
    let piece = r.result.segments[0]
    let moved = piece.pairTransitions.filter { $0.pair == .external(body: 0, external: 0) }
    try expect(r.events.map(eventName) == ["retreat(0,behind,cover,[0])"] && moved.map { "\($0.from)->\($0.to)" } == ["deferred->excluded"],
               "HD6 (c): the cover retreat must move the deferred window pair to excluded: \(r.events.map(eventName)) \(moved)")
    try expect(separation > 0.0 && abs(piece.separationRelease + separation) <= 1e-12 * separation && moved[0].separationSwitched == piece.separationRelease,
               "HD6 (c): separationRelease \(piece.separationRelease) must be -E_sep(x0) = \(-separation)")
    let storedBefore = before.storedEnergy(positions: x0)
    let jump = world.storedEnergy(positions: x0, external: before.committedExternal) - storedBefore
    try expect(abs(jump - piece.separationRelease) <= 1e-12 * max(storedBefore, separation),
               "HD6 (c): the stored-energy jump \(jump) J of the switch at x0 must be the booked separationRelease \(piece.separationRelease) J")
    var residuals: [Double] = [], releases: [Double] = []
    for substeps in [2, 4, 8] {
        var w = try coveredWorld()
        for _ in 0..<60 { _ = w.step(dt: frameDt, substeps: 2, gravity: .zero) }
        w.setDiagnostics(.all)
        let run = try unifiedLedgerRun(&w, frames: 60...80, substeps: substeps) { _, _ in }
        residuals.append(run.residual)
        releases.append(run.rows["separationRelease"] ?? 0.0)
    }
    try expect(abs(residuals[1]) < abs(residuals[0]) && abs(residuals[2]) < abs(residuals[1]) && abs(residuals[2]) <= 1e-3 * separation
               && releases.allSatisfy { abs($0 + separation) <= 1e-3 * separation },
               "HD6 (c): the ledger over the cover retreat must close: residuals \(residuals), separationRelease \(releases), E_sep(x0) \(separation)")
    summary.append("(c) retreat=\(trigger) storedJumpAtX0=\(jump) separationRelease=\(piece.separationRelease) Esep(x0)=\(separation) ledgerResiduals(2,4,8 substeps, frames 60-80)=\(residuals) separationReleaseRows=\(releases)")
    print("HD6 " + summary.joined(separator: " | "))
}

/// Review H4: an asymmetric fan body (32 outline vertices plus a centre) whose outline is not symmetric under any
/// rotation, so a wrong pose of the free reference form changes w_free.
private func asymmetricRetreatBody(angle: Double, offset: Vec2, deform: (Vec2) -> Vec2 = { $0 }) throws -> (kernel: Kernel, posedRest: [Vec2]) {
    let center = Vec2(x: 0.0, y: 0.3)
    let outline = (0..<32).map { k -> Vec2 in
        let p = 2.0 * Double.pi * Double(k) / 32.0
        return center + Vec2(x: 0.2 * cos(p) + 0.04 * cos(2.0 * p), y: 0.1 * sin(p) + 0.015 * sin(3.0 * p))
    }
    let rest = outline + [center]
    let (c, s) = (cos(angle), sin(angle))
    let posed = rest.map { r -> Vec2 in
        let u = r - center
        return center + offset + Vec2(x: c * u.x - s * u.y, y: s * u.x + c * u.y)
    }
    let now = posed.map { deform($0 - center - offset) + center + offset }
    let kernel = try fanKernel(boundary: Array(now.prefix(32)), center: now[32], mu: 60.0, mass: 2e-3, tau: 0.04, rest: rest)
    return (kernel, Array(posed.prefix(32)))
}

/// The 1.x `SoftBalloon.restFrameRotation` fit transcribed on unit weights over the outline (the World's reading), and the
/// rest outline posed with it: rotated about its centroid and moved to the current outline's centroid.
private func transcribedFreeShape(now: [Vec2], rest: [Vec2]) -> [Vec2] {
    let cNow = now.reduce(Vec2.zero, +) / Double(now.count), cRest = rest.reduce(Vec2.zero, +) / Double(rest.count)
    var dot = 0.0, crs = 0.0
    for (r0, p0) in zip(rest, now) {
        let r = r0 - cRest, p = p0 - cNow
        dot += r.x * p.x + r.y * p.y
        crs += r.x * p.y - r.y * p.x
    }
    let len = (dot * dot + crs * crs).squareRoot()
    let (c, s) = len > 1e-18 && len.isFinite ? (dot / len, crs / len) : (1.0, 0.0)
    return rest.map { r0 in
        let u = r0 - cRest
        return cNow + Vec2(x: c * u.x - s * u.y, y: s * u.x + c * u.y)
    }
}

private func testHF1FreeShapePose() throws {
    // Review H4: the free reference form of the readings is the rest shape posed by the 1.x restFrameRotation fit. On an
    // asymmetric body rigidly rotated by several angles (and moved) it must coincide with the rigidly posed rest outline
    // (1e-12 m) and give q = 0 along every direction (1e-12); on a deformed state it must be bitwise the transcribed 1.x
    // fit; and the controller's readings of a World frame must carry exactly this form.
    var worstPose = 0.0, worstSqueeze = 0.0, frameChecks = 0
    let directions = [Vec2(x: 1, y: 0), Vec2(x: 0, y: 1), Vec2(x: 0.6, y: 0.8), Vec2(x: -0.8, y: 0.6)]
    for angle in [0.3, 1.2, 2.5, -2.0, Double.pi] {
        let (kernel, posed) = try asymmetricRetreatBody(angle: angle, offset: Vec2(x: 0.05, y: -0.02))
        var world = try World(bodies: [kernel], configuration: retreatConfiguration())
        let free = world.retreatFreeShape(body: 0)
        let pose = zip(free, posed).map { ($0 - $1).length }.max()!
        let boundary = world.outerBoundary(body: 0).map { world.bodies[0].kernel.state.positions[$0] }
        let squeeze = directions.map { abs(1.0 - P3RetreatController.projectedWidth(boundary, along: $0) / P3RetreatController.projectedWidth(free, along: $0)) }.max()!
        worstPose = max(worstPose, pose)
        worstSqueeze = max(worstSqueeze, squeeze)
        try expect(pose <= 1e-12 && squeeze <= 1e-12, "HF1 angle \(angle): the free form must be the rigidly posed rest outline (\(pose) m) with q = 0 (\(squeeze))")
        _ = try retreatFrames(&world, frames: 1, label: "HF1 angle \(angle)")
        frameChecks += 1
        try expect(world.retreat.lastReadings[0].freeShape == free, "HF1 angle \(angle): the controller readings must carry the posed free form")
    }
    // A deformed state (squashed along the rotated long axis and sheared): bitwise the transcribed fit.
    let (kernel, _) = try asymmetricRetreatBody(angle: 0.9, offset: Vec2(x: -0.03, y: 0.01)) { u in Vec2(x: 0.8 * u.x + 0.05 * u.y, y: 1.1 * u.y) }
    let world = try World(bodies: [kernel], configuration: retreatConfiguration())
    let outline = world.outerBoundary(body: 0)
    let transcribed = transcribedFreeShape(now: outline.map { kernel.state.positions[$0] }, rest: outline.map { kernel.reference.restPositions[$0] })
    try expect(world.retreatFreeShape(body: 0) == transcribed, "HF1: on a deformed state the free form must be bitwise the transcribed 1.x fit")
    print("HF1 angles=[0.3,1.2,2.5,-2.0,pi] worstPoseError=\(worstPose) worstAbsSqueezeAtRest=\(worstSqueeze) readingsChecked=\(frameChecks) deformedBitwise=true")
}


private func testH2LayerAtomicity() throws {
    // H2: (a) a failed piece leaves the controller state, the RNG, the events, the flags and the waiting commands as they
    // were (W16 squeeze, seed infeasible), and the next attempt recomputes the same frame, also when the failing frame
    // carries a controller event (e: a spawned-behind return); (b) a split without an opposed
    // contact (W22's wall push, slider 0) retreats nothing; (c) with both directions enabled the same seed draws the same
    // layers; (d) setRetreatDisabled during a retreat returns the ball at once through the deferred state, and a sticky
    // layer command resets the cause.
    do {
        let thickness = 1e-3, length = 0.01
        let rail0 = (0...4).map { Vec2(x: Double($0) * length / 4.0, y: 0.0) }
        let rail1 = rail0.map { $0 + Vec2(x: 0.0, y: thickness) }
        let strip = try stripKernel(rail0: rail0, rail1: rail1)
        let gap = 0.5 * hContact
        let lower = movingRectangle(x0: -0.01, x1: 0.02, y0: -gap - 0.01, y1: -gap, velocity: Vec2(x: 0.0, y: 1.5))
        let upper = movingRectangle(x0: -0.01, x1: 0.02, y0: thickness + gap, y1: thickness + gap + 0.01, velocity: Vec2(x: 0.0, y: -1.5))
        var configuration = retreatConfiguration(squeeze: 0)
        configuration.obstacles = [lower, upper]
        var world = try World(bodies: [strip], configuration: configuration)
        world.commandLayer(.front, body: 0, sticky: false)
        let states = world.retreat.states, random = world.retreat.random, commands = world.retreat.commands
        let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(result.stopReason == .seedInfeasible, "H2 (a): the squeeze must fail: \(result.stopReason)")
        try expect(world.retreat.states == states && world.retreat.random == random && world.retreat.commands == commands && world.retreat.events.isEmpty
                   && world.retreat.frames == 0 && world.layers == [.normal] && world.pairFilter.pendingLayers == [.front],
                   "H2 (a): a failed piece must leave the controller and the waiting layer command unchanged")
        let pending = world.retreat.pending!
        _ = world.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(world.retreat.pending!.states == pending.states && world.retreat.pending!.random == pending.random, "H2 (a): the retry recomputes the same frame")
        // (e) A controller event in a failing frame: a disc registered as spawned behind (no windows) returns at the next
        // frame; that frame fails (the plates reach the strip), so the return, its layer and the cleared cause stay
        // uncommitted.
        // The W16 plates held still for the first 1 ms: the first frame (1 ms) commits, every piece of the second fails.
        func heldPlate(_ y0: Double, _ y1: Double, _ v: Double) -> KinematicPolyline {
            KinematicPolyline(vertices: [Vec2(x: -0.01, y: y0), Vec2(x: 0.02, y: y0), Vec2(x: 0.02, y: y1), Vec2(x: -0.01, y: y1)],
                              keyframes: [KinematicKeyframe(time: 0.0, offset: .zero), KinematicKeyframe(time: 1e-3, offset: .zero), KinematicKeyframe(time: 1.001, offset: Vec2(x: 0.0, y: v))])
        }
        let lower2 = heldPlate(-gap - 0.01, -gap, 1.5), upper2 = heldPlate(thickness + gap, thickness + gap + 0.01, -1.5)
        var spawned = retreatConfiguration(squeeze: 0)
        spawned.obstacles = [lower2, upper2]
        var mixed = try World(bodies: [strip, try layerDisc(center: Vec2(x: 0.5, y: 0.0))], configuration: spawned, layers: [.normal, .back])
        mixed.registerSpawnedBehind(body: 1)
        let first = mixed.step(dt: 1e-3, substeps: 1, gravity: .zero)
        try expect(first.stopReason.isSuccess && mixed.retreat.states[1].reason == .spawnedBehind && mixed.layers == [.normal, .back], "H2 (e): the first frame registers the spawned-behind cause: \(first.stopReason)")
        let failing = mixed.step(dt: hSegment, substeps: 1, gravity: .zero)
        try expect(!failing.stopReason.isSuccess && mixed.retreat.pending?.events.map { eventName($0) } == ["return(1,spawnedBehind)"],
                   "H2 (e): the second frame must fail with the return pending: \(failing.stopReason), \(String(describing: mixed.retreat.pending?.events))")
        try expect(mixed.layers == [.normal, .back] && mixed.retreat.states[1].reason == .spawnedBehind && mixed.retreat.events.isEmpty && mixed.pairFilter.pendingLayers[1] == .normal,
                   "H2 (e): the failed frame must leave the layer, the cause and the events committed before it: layers \(mixed.layers), reason \(String(describing: mixed.retreat.states[1].reason)), events \(mixed.retreat.events.count)")
    }
    do {
        let body = try fanKernel(boundary: circle(center: .zero, radius: 0.005, count: 16), center: .zero, mu: 60.0, mass: 1e-4)
        let gap = 0.5 * hContact
        let wall = movingRectangle(x0: -0.005 - gap - 0.01, x1: -0.005 - gap, y0: -0.02, y1: 0.02, velocity: Vec2(x: 3e-3 / hSegment, y: 0.0), stop: hSegment)
        var configuration = retreatConfiguration(squeeze: 0)
        configuration.obstacles = [wall]
        var world = try World(bodies: [body], configuration: configuration)
        var splits = 0
        for frame in 0..<12 {
            let result = world.step(dt: hSegment, substeps: 1, gravity: .zero)
            try expect(result.stopReason.isSuccess, "H2 (b) frame \(frame): \(result.stopReason)")
            splits += result.splits
        }
        try expect(splits > 0 && world.retreat.events.isEmpty && world.layers == [.normal], "H2 (b): a split must not retreat: splits \(splits), events \(world.retreat.events.map(eventName))")
    }
    var draws: [[String]] = []
    for seed in [UInt64(7), 7] {
        var world = try pressWorld(squeeze: 50, holdBottom: 0.12)
        var configuration = world.configuration
        configuration.retreat = WorldRetreatConfiguration(settings: P3RetreatSettings(maxSqueezeSlider: 50, frontEnabled: true, behindEnabled: true, behindProbability: 50), seed: seed)
        world = try World(bodies: world.bodies.map(\.kernel), configuration: configuration)
        _ = try retreatFrames(&world, frames: 60, label: "H2 (c)")
        draws.append(world.retreat.events.map(eventName))
    }
    try expect(draws[0] == draws[1] && !draws[0].isEmpty, "H2 (c): the same seed must draw the same layers: \(draws)")
    do {
        var world = try pressWorld(squeeze: 50, holdBottom: 0.12, liftAt: 2.0)
        let records = try retreatFrames(&world, frames: 60, label: "H2 (d)") { w, frame in if frame == 50 { w.setRetreatDisabled(true, body: 0) } }
        let names = records.flatMap { $0.events.map(eventName) }
        let back = firstFrame(records, "disabledReturn")
        try expect(back == 50 && names.last == "disabledReturn(0)" && world.layers == [.normal] && records[50].result.segments[0].pairTransitions.contains { $0.pair == .external(body: 0, external: 0) && $0.to == .deferred },
                   "H2 (d): setRetreatDisabled must return the ball at the next frame through the deferred state: \(names), \(records[50].result.segments[0].pairTransitions)")
        var sticky = try pressWorld(squeeze: 50, holdBottom: 0.12, liftAt: 2.0)
        _ = try retreatFrames(&sticky, frames: 45, label: "H2 (d) sticky")
        try expect(sticky.retreat.states[0].reason == .squeeze, "H2 (d): retreated before the sticky command")
        sticky.commandLayer(.front, body: 0, sticky: true)
        _ = try retreatFrames(&sticky, frames: 30, label: "H2 (d) sticky")
        try expect(sticky.retreat.states[0].reason == nil && sticky.layers == [.front], "H2 (d): a sticky command resets the cause and holds the layer: \(String(describing: sticky.retreat.states[0].reason)) \(sticky.layers)")
        print("H2 failedPieceAtomic=true splitNoRetreat=true sameSeedDraws=\(draws[0]) disabledReturnFrame=\(back!) stickyReset=true")
    }
    // (f) Review H1: the attempt of the trigger frame fails after the controller drew the retreat (its frame start runs,
    // as in (a): a failed step leaves the World at the end of `prepareRetreatFrame`), and the retry decides differently:
    // setRetreatDisabled arrives in between, or the retry takes a shorter dt so the 0.16 s squeeze delay is not met. The
    // stale back-layer command of the failed attempt must be withdrawn: after the retry and over the next 60 frames the
    // committed layer is behind exactly while the controller holds a cause.
    var retries: [String] = []
    do {
        var probe = try pressWorld(squeeze: 50, holdBottom: 0.12)
        let trigger = firstFrame(try retreatFrames(&probe, frames: 60, label: "H2 (f) probe"), "retreat")!
        for variant in ["disable", "shorter dt"] {
            var world = try pressWorld(squeeze: 50, holdBottom: 0.12)
            _ = try retreatFrames(&world, frames: trigger, label: "H2 (f) \(variant)")
            world.prepareRetreatFrame(dt: frameDt)
            try expect(world.retreat.pending?.events.map(eventName) == ["retreat(0,behind,squeeze,[0])"] && world.pairFilter.pendingLayers == [.back] && world.layers == [.normal],
                       "H2 (f) \(variant): the failed attempt draws the retreat: \(String(describing: world.retreat.pending?.events.map(eventName)))")
            let before = world.retreat.events.count
            let dt = variant == "disable" ? frameDt : frameDt / 8.0
            if variant == "disable" { world.setRetreatDisabled(true, body: 0) }
            let result = world.step(dt: dt, substeps: 2, gravity: .zero)
            let events = Array(world.retreat.events[before...])
            try expectLayerAtomicity(world, result, events: events, label: "H2 (f) \(variant) retry")
            try expect(world.layers == [world.retreat.states[0].isRetreated ? .back : .normal] && world.pairFilter.pendingLayers == [nil],
                       "H2 (f) \(variant): the retry must commit the layer of its own decision: layers \(world.layers), reason \(String(describing: world.retreat.states[0].reason)), events \(events.map(eventName))")
            let expectedRetry = variant == "disable" ? ["retreat(0,behind,squeeze,[0])", "disabledReturn(0)"] : []
            try expect(events.map(eventName) == expectedRetry && world.layers == [.normal], "H2 (f) \(variant): retry events \(events.map(eventName)), layers \(world.layers)")
            let after = try retreatFrames(&world, frames: 60, label: "H2 (f) \(variant) after")
            try expect(after.allSatisfy { $0.layers == [$0.state.isRetreated ? .back : .normal] },
                       "H2 (f) \(variant): the committed layer must follow the controller cause: \(after.map { "\($0.layers[0]):\(String(describing: $0.state.reason))" })")
            let names = after.flatMap { $0.events.map(eventName) }
            try expect(variant == "disable" ? names.isEmpty : names == ["retreat(0,behind,squeeze,[0])", "return(0,squeeze)"],
                       "H2 (f) \(variant): events after the retry \(names)")
            retries.append("\(variant): retry=\(events.map(eventName)) after=\(names) endLayer=\(world.layers[0])")
        }
    }
    print("H2-f staleLayerCommandWithdrawn " + retries.joined(separator: " | "))
}

/// Two light layer discs (0.2 g per particle, M = 5 g, weight 0.049 N < F_sep): A stands on the ground 2h above it, B is A
/// shifted up so their material domains overlap by `fraction` of A's area; A starts behind and returns at t = 0.
private func stackedWorld(fraction: Double, drive: WorldSeparationDrive?) throws -> World {
    let a = try layerDiscLight(center: Vec2(x: 0.0, y: 0.02 + 2.0 * hContact))
    let area = Geometry.netArea(positions: a.state.positions, rings: a.reference.rings)
    var lower = 0.0, upper = 0.04
    for _ in 0..<80 {
        let middle = 0.5 * (lower + upper)
        let overlap = materialOverlap(a.state.positions, a.reference.rings, a.state.positions.map { $0 + Vec2(x: 0.0, y: middle) }, a.reference.rings).area
        if overlap > fraction * area { lower = middle } else { upper = middle }
    }
    let b = translated(a, by: Vec2(x: 0.0, y: 0.5 * (lower + upper)))
    var configuration = WorldConfiguration(boundaryDrag: .decision270, ground: Ground(y: 0.0))
    configuration.separationDrive = drive
    var world = try World(bodies: [a, b], configuration: configuration, layers: [.back, .normal])
    world.setLayer(.normal, body: 0)
    return world
}

private func layerDiscLight(center: Vec2, radius: Double = 0.02, count: Int = 24) throws -> Kernel {
    try fanKernel(boundary: circle(center: center, radius: radius, count: count), center: center, mu: 60.0, mass: 2e-4, tau: 0.04)
}

private let hGravity = Vec2(x: 0.0, y: -9.80665)

private func testC13StackedRejoinSeparates() throws {
    // C4 of P3-C1: stacked rejoin under gravity. Root cause: the saturated E_sep pushes with P_sep times the overlap chord,
    // which vanishes as the overlap shrinks, so B settles on A at the chord where P_sep c = W_B and the pair stays deferred.
    // Fix: the separation drive (minimum progress 0.2 m/s along the frozen centroid direction, force <= F_sep + W_A + W_B).
    // Gate: with the drive the pair is admitted within 1 s for 30, 10 and 3 % overlap, centroid speed <= 0.7 m/s, vertex
    // speed <= 1 m/s, no crossing, and the pair stays admitted; without it (P3-C1) it is still deferred after 1 s for all
    // three.
    var summary: [String] = []
    for fraction in [0.30, 0.10, 0.03] {
        var off = try stackedWorld(fraction: fraction, drive: nil)
        var offSpeed = 0.0
        for frame in 0..<120 {
            let r = off.step(dt: frameDt, substeps: 2, gravity: hGravity)
            try expect(r.stopReason.isSuccess, "C13 \(fraction) without drive frame \(frame): \(r.stopReason)")
            for body in off.bodies { offSpeed = max(offSpeed, centroidVelocity(body.kernel.state).length) }
        }
        try expect(off.pairState(0, 1) == .deferred, "C13 \(fraction): without the drive the stacked pair must still be deferred after 1 s (the P3-C1 limitation): \(off.pairState(0, 1))")
        var world = try stackedWorld(fraction: fraction, drive: .standard)
        var admittedAt: Int?
        var centroidSpeed = 0.0, vertexSpeed = 0.0, work = 0.0, drives = 0
        for frame in 0..<150 {
            let r = world.step(dt: frameDt, substeps: 2, gravity: hGravity)
            try expect(r.stopReason.isSuccess && world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "C13 \(fraction) frame \(frame): \(r.stopReason)")
            for s in r.segments { work += s.separationDriveWork; drives += s.separationDrives }
            // CD1's speed bounds apply to the separation (up to the admission); afterwards B may roll off A and fall.
            if admittedAt == nil {
                for body in world.bodies { centroidSpeed = max(centroidSpeed, centroidVelocity(body.kernel.state).length) }
                vertexSpeed = max(vertexSpeed, maxVertexSpeed(world))
            }
            if admittedAt == nil && world.pairState(0, 1) == .admitted { admittedAt = frame }
        }
        guard let at = admittedAt else { throw TestFailure.assertion("C13 \(fraction): the drive must separate the stacked pair") }
        let bLowest = world.bodies[1].kernel.state.positions.map(\.y).min()!, aHighest = world.bodies[0].kernel.state.positions.map(\.y).max()!
        try expect(Double(at + 1) * frameDt <= 1.0 && centroidSpeed <= 0.7 && vertexSpeed <= 1.0 && world.pairState(0, 1) == .admitted,
                   "C13 \(fraction): admitted at \(Double(at + 1) * frameDt) s, centroid speed \(centroidSpeed) (without drive \(offSpeed)), vertex speed \(vertexSpeed), drive work \(work), B lowest \(bLowest) vs A highest \(aHighest)")
        summary.append("\(fraction): withoutDrive=deferred@1s(maxCentroidSpeed \(offSpeed)) admitted=\(Double(at + 1) * frameDt)s driveTerms=\(drives) driveWork=\(work) maxCentroidSpeed=\(centroidSpeed) maxVertexSpeed=\(vertexSpeed) endGap=\(bLowest - aHighest)")
    }
    print("C13 " + summary.joined(separator: " | "))
}

private func testC14ContainmentProgresses() throws {
    // C5 of P3-C1: a small disc (r 8 mm) wholly inside B's material (r 30 mm, 36 edges), centred and 10 mm off centre,
    // zero gravity. Root cause: A_ov = area(A) under any small translation, so grad A_ov is only A's own area gradient: no
    // net force, E_sep only squeezes A. Fix: the separation drive (direction from A's centroid to B's, +y when they
    // coincide). Gate: admitted within 1 s, never while a boundary vertex of A lies in B's material (checked here), no
    // crossing after; without the drive still deferred after 1 s.
    var summary: [String] = []
    for offset in [0.0, 0.01] {
        for drive in [nil, WorldSeparationDrive.standard] {
            let a = try layerDisc(center: Vec2(x: offset, y: 0.0), radius: 0.008)
            let b = try layerDisc(center: .zero, radius: 0.03, count: 36)
            var configuration = WorldConfiguration(boundaryDrag: .decision270)
            configuration.separationDrive = drive
            var world = try World(bodies: [a, b], configuration: configuration, layers: [.back, .normal])
            world.setLayer(.normal, body: 0)
            var admittedAt: Int?
            var speed = 0.0
            for frame in 0..<120 {
                let x0 = world.bodies.map(\.kernel.state.positions)
                let contained = world.bodies[0].boundaryVertices.contains { World.pointInMaterial(x0[0][$0], rings: b.reference.rings, positions: x0[1]) }
                let r = world.step(dt: frameDt, substeps: 2, gravity: .zero)
                try expect(r.stopReason.isSuccess, "C14 \(offset) frame \(frame): \(r.stopReason)")
                if contained && r.segments[0].pairTransitions.contains(where: { $0.to == .admitted }) { throw TestFailure.assertion("C14 \(offset): admitted while contained") }
                if admittedAt == nil && world.pairState(0, 1) == .admitted { admittedAt = frame }
                if admittedAt != nil { try expect(world.endStateViolation(world.bodies.map(\.kernel.state.positions)) == nil, "C14 \(offset) frame \(frame): crossing") }
                speed = max(speed, maxVertexSpeed(world))
            }
            if drive == nil {
                try expect(admittedAt == nil, "C14 \(offset): without the drive the contained pair must stay deferred (P3-C1)")
            } else {
                guard let at = admittedAt else { throw TestFailure.assertion("C14 \(offset): the drive must move the contained disc out") }
                summary.append("offset=\(offset) admitted=\(Double(at + 1) * frameDt)s maxVertexSpeed=\(speed)")
            }
        }
    }
    print("C14 withoutDrive=deferred@1s " + summary.joined(separator: " | "))
}

private func testC15SeparationDriveTerms() throws {
    // The separation drive in the World: the frozen force F = clamp(M_red (v_d h - (s(y) - s(x0))) / h^2, 0, F_d) against
    // an independent evaluation, no term when the prediction already separates at v_d, the closed form -F (s - s0), central
    // differences, equal and opposite forces, no row, and the ledger (with the drive's work booked the stacked fixture
    // closes and shrinks with the substeps; the drive's work exceeds ten times the finest residual).
    var world = try stackedWorld(fraction: 0.30, drive: .standard)
    _ = world.step(dt: frameDt, substeps: 2, gravity: hGravity)
    try expect(world.pairState(0, 1) == .deferred, "C15: the stacked pair must be deferred")
    let h = 1.0 / 240.0
    var summary: [String] = []
    for upward in [0.0, 0.5] {
        var bodies = world.bodies.map(\.kernel)
        for k in bodies.indices { bodies[k].state.velocities = bodies[k].state.velocities.map { _ in Vec2(x: 0.0, y: k == 1 ? upward : 0.0) } }
        let x0 = bodies.map(\.state.positions)
        let y = bodies.indices.map { bodies[$0].globalInertialTarget(h: h, gravity: hGravity * world.weightRatio(body: $0)) }
        let masses = bodies.map { $0.state.inverseMasses.reduce(0.0) { $0 + 1.0 / $1 } }
        func centroid(_ x: [Vec2], _ k: Int) -> Vec2 { zip(x, bodies[k].state.inverseMasses).reduce(Vec2.zero) { $0 + $1.0 / $1.1 } / masses[k] }
        let n = (centroid(x0[1], 1) - centroid(x0[0], 0)) / (centroid(x0[1], 1) - centroid(x0[0], 0)).length
        let s0 = Vec2.dot(n, centroid(x0[1], 1) - centroid(x0[0], 0)), sy = Vec2.dot(n, centroid(y[1], 1) - centroid(y[0], 0))
        let cap = 0.1 + (masses[0] + masses[1]) * 9.80665
        let expected = min(max(masses[0] * masses[1] / (masses[0] + masses[1]) * (WorldSeparationDrive.standard.speed * h - (sy - s0)) / (h * h), 0.0), cap)
        let terms = world.separationDriveTerms(.standard, x0: x0, y: y, h: h, gravity: hGravity)
        if upward > 0.0 {
            try expect(expected == 0.0 && terms.isEmpty, "C15 ahead: a pair predicted to separate faster than v_d gets no drive: \(expected), \(terms.count)")
            summary.append("ahead: terms=0")
            continue
        }
        try expect(terms.count == 1 && abs(terms[0].force - expected) <= 1e-9 * cap && abs(terms[0].cap - cap) <= 1e-12 && (terms[0].direction - n).length <= 1e-12,
                   "C15 rest: force \(terms.first?.force ?? .nan) vs \(expected), cap \(terms.first?.cap ?? .nan) vs \(cap)")
        let term = terms[0]
        let layout = world.makeLayout(bodyIndices: [0, 1], external: [])
        let positions = islandPositionsOf([x0[0], x0[1].map { $0 + n * 0.003 }])
        let c = term.evaluate(positions: positions, offsetA: layout.particleOffsets[0], offsetB: layout.particleOffsets[1], dofByParticle: layout.dofByParticle)
        let gradient = c.denseGradient(dofCount: layout.dofCount)
        try expect(abs(c.energy - (-term.force * 0.003)) <= 1e-12 * term.force && c.rows.isEmpty, "C15: closed form \(c.energy), rows \(c.rows.count)")
        let sumX = stride(from: 0, to: layout.dofCount, by: 2).reduce(0.0) { $0 + gradient[$1] }, sumY = stride(from: 1, to: layout.dofCount, by: 2).reduce(0.0) { $0 + gradient[$1] }
        try expect(abs(sumX) <= 1e-12 * cap && abs(sumY) <= 1e-12 * cap, "C15: the drive must be equal and opposite: \(sumX), \(sumY)")
        var worstFD = 0.0
        for dof in stride(from: 0, to: layout.dofCount, by: 5) {
            var plus = positions, minus = positions
            let particle = layout.dofByParticle.firstIndex(of: dof - dof % 2)!
            if dof % 2 == 0 { plus[particle].x += 1e-7; minus[particle].x -= 1e-7 } else { plus[particle].y += 1e-7; minus[particle].y -= 1e-7 }
            let e = { (p: [Vec2]) in term.evaluate(positions: p, offsetA: layout.particleOffsets[0], offsetB: layout.particleOffsets[1], dofByParticle: layout.dofByParticle).energy }
            worstFD = max(worstFD, abs((e(plus) - e(minus)) / 2e-7 - gradient[dof]) / cap)
        }
        try expect(worstFD <= 1e-7, "C15: central differences \(worstFD)")
        summary.append("rest: force=\(term.force) expected=\(expected) cap=\(cap) direction=(\(n.x),\(n.y)) fd=\(worstFD)")
    }
    var runs: [UnifiedLedger] = []
    for substeps in [8, 16, 32] {
        // 10 % stacked, the 0.15 s before the admission (the admission's timing jumps with the substeps).
        var w = try stackedWorld(fraction: 0.10, drive: .standard)
        runs.append(try unifiedLedgerRun(&w, frames: 0...17, substeps: substeps, gravity: hGravity) { _, _ in })
    }
    let closure = try expectUnifiedClosure("C15 stacked drive", runs, matter: ["separationDriveWork"], firstOrder: true)
    let unbooked = runs[2].residual + (runs[2].rows["separationDriveWork"] ?? 0.0)
    print("C15 \(summary.joined(separator: " ")) \(closure) residualWithoutDriveWork=\(unbooked)")
}

/// Island positions of the two-body layout [0, 1] without external geometry.
private func islandPositionsOf(_ bodies: [[Vec2]]) -> [Vec2] { bodies[0] + bodies[1] }

private func testC16WindowSeparationTerms() throws {
    // Window E_sep in the World: the assembly carries P_sep Hub(A_ov) of the deferred window pair (closed form, P_sep of the
    // ball), its gradient matches central differences over the ball's DOFs and the window rate dE/dW . dW matches central
    // differences of E(x, W(t)) in the window's translation; a translating window over a deferred disc books that work in
    // `externalWork`, and the ledger closes (first order), which it does not without it.
    let disc = try retreatDisc()
    var world = try World(bodies: [disc], configuration: retreatConfiguration())
    let rect = coveringWindow(disc, fraction: 0.2)
    let moving = pathWindow([(0.0, rect), (1.0, translatedRectangle(rect, Vec2(x: -0.3, y: 0.0)))])
    _ = try world.insertWindow(moving)
    let frames = world.committedExternal
    let layout = world.makeLayout(bodyIndices: [0], external: frames)
    let positions = world.islandPositions(layout: layout, bodyPositions: [disc.state.positions], external: frames)
    let overlap = world.windowOverlap(body: 0, external: 0, positions: [disc.state.positions], frames: frames)
    let potential = world.windowSeparationPotential(body: 0)
    let closed = separationClosedForm(area: overlap.area, normalAreas: [disc.reference.fillCurve.normalArea])
    var system = emptySystem(layout.dofCount)
    world.addSeparationTerms(layout: layout, positions: positions, to: &system)
    try expect(abs(system.energy - closed.energy) <= 1e-12 * closed.energy && abs(potential.pressure - closed.pressure) <= 1e-15, "C16: energy \(system.energy) vs \(closed.energy)")
    var worst = 0.0
    for dof in stride(from: 0, to: layout.dofCount, by: 3) {
        let particle = layout.dofByParticle.firstIndex(of: dof - dof % 2)!
        var plus = disc.state.positions, minus = disc.state.positions
        let step = 1e-8
        if dof % 2 == 0 { plus[particle].x += step; minus[particle].x -= step } else { plus[particle].y += step; minus[particle].y -= step }
        let fd = (world.windowSeparationEnergy(body: 0, external: 0, positions: [plus], frames: frames) - world.windowSeparationEnergy(body: 0, external: 0, positions: [minus], frames: frames)) / (2.0 * step)
        worst = max(worst, abs(fd - system.gradient[dof]) / closed.pressure)
    }
    let frames1 = world.externalFrames(at: 1e-3)
    let rate = world.windowSeparationRate(layout: layout, positions: positions, obstacle: 0, frame: frames[0], nodeChange: ExternalFrame.displacements(from: frames[0], to: frames1[0]))
    let fdRate = world.windowSeparationEnergy(body: 0, external: 0, positions: [disc.state.positions], frames: frames1) - world.windowSeparationEnergy(body: 0, external: 0, positions: [disc.state.positions], frames: frames)
    try expect(worst <= 1e-5 && abs(rate - fdRate) <= 1e-3 * abs(fdRate), "C16: gradient FD \(worst), rate \(rate) vs difference \(fdRate)")
    var runs: [UnifiedLedger] = []
    for substeps in [8, 16, 32] {
        // The insertion is booked with the next piece (separationAdmission), so the ledger starts before it.
        var w = try World(bodies: [disc], configuration: retreatConfiguration(ledger: true))
        runs.append(try unifiedLedgerRun(&w, frames: 0...11, substeps: substeps) { world, frame in if frame == 0 { _ = try? world.insertWindow(moving) } })
    }
    let summary = try expectUnifiedClosure("C16 moving window over a deferred disc", runs, matter: ["externalWork", "separationAdmission"])
    print("C16 E_sep=\(system.energy) closed=\(closed.energy) gradientFD=\(worst) rate=\(rate) difference=\(fdRate) \(summary)")
}

// MARK: P3-E1 environment medium, species and per-particle masses (design E.4; phase3-p3e1-medium-2026-09-26)

/// kappa_knot of the E gates: the product default, or P3E1_KAPPA (scan runs only; the gate runs leave it unset).
private let e1Kappa: Double = ProcessInfo.processInfo.environment["P3E1_KAPPA"].flatMap(Double.init) ?? WorldMassDistribution.productKnotThickness
private let e1Gravity = Vec2(x: 0.0, y: -9.80665)

/// One registered round (face-only 271 construction, 1.x inertial mass, mole path) with the P3-E1 options; species before
/// the registration (`setNextGas`), so the registration's per-particle masses already carry it.
private func mediumWorld(
    _ f: GasFixture, positions: [Vec2]? = nil, velocity: Vec2 = .zero, velocities: [Vec2]? = nil, drag: Bool, knot: Double, perParticle: Bool = false,
    species: WorldGasSpecies = .air, configuration: WorldConfiguration = WorldConfiguration(boundaryDrag: .decision270),
    liquidVolume: Double = 0.0, settings: WorldGasSettings = WorldGasSettings()
) throws -> World {
    var kernel = try assetKernel(f.asset, positions: positions, velocity: velocity, totalMass: f.inertial, airDrag: drag ? f.airDrag : 0.0)
    if let velocities { kernel.state.velocities = velocities }
    var world = try World(bodies: [kernel], configuration: configuration, weightRatios: [f.ratio])
    world.setGasSettings(settings)
    try world.setNextGas(species)
    world.registerGas(body: 0, registration: f.registration, molePath: true, liquidVolume: liquidVolume, knotThickness: knot, perParticle: perParticle)
    return world
}

private func rotated(_ positions: [Vec2], by angle: Double) -> [Vec2] {
    let c = positions.reduce(Vec2.zero, +) / Double(positions.count)
    let (cs, sn) = (cos(angle), sin(angle))
    return positions.map { p in let r = p - c; return c + Vec2(x: cs * r.x - sn * r.y, y: sn * r.x + cs * r.y) }
}

private func maxRelative(_ a: [Double], _ b: [Double]) -> Double {
    zip(a, b).reduce(0.0) { max($0, abs($1.0 - $1.1) / max(abs($1.1), 1e-300)) }
}

private func inertialMasses(_ world: World, body: Int = 0) -> [Double] {
    world.bodies[body].kernel.state.inverseMasses.map { $0 > 0.0 ? 1.0 / $0 : 0.0 }
}

/// Knot direction (mean of the two knot vertices minus the mass centroid) and its angle from straight down (rad).
private func knotDown(_ world: World, _ f: GasFixture) -> (direction: Vec2, angle: Double) {
    let state = world.bodies[0].kernel.state
    let knot = (state.positions[f.asset.knotPair.0] + state.positions[f.asset.knotPair.1]) * 0.5
    let d = knot - massCentroid(state).centroid
    return (d, acos(max(-1.0, min(1.0, -d.y / d.length))))
}

/// Rigid-body angular acceleration about the mass centroid of per-particle forces m_w,i g at rest (alpha = sum r x F / I).
private func restAngularAcceleration(_ world: World, gravity: Vec2) -> Double {
    let state = world.bodies[0].kernel.state
    let c = massCentroid(state).centroid
    let weights = world.weightMasses(body: 0)
    var torque = 0.0, inertia = 0.0
    for i in state.positions.indices where state.inverseMasses[i] > 0.0 {
        let r = state.positions[i] - c
        torque += Vec2.cross(r, gravity * weights[i])
        inertia += r.lengthSquared / state.inverseMasses[i]
    }
    return torque / inertia
}

private func testE1PerParticleMassRegression() throws {
    // Design E1: kappa_knot = 1 and no liquid. (a) Bypass: the World's default registration keeps the uniform 270 scaling
    // (no distribution, no per-particle ratios, no medium record), so every earlier gate runs the earlier code (their logs
    // compare line by line with the base, README). (b) The per-particle path with kappa_knot = 1 against that bypass on the
    // phase-2 W34 input (free fall, drag, swirl) and the D5 input (the round resting on its knot on the ground): per
    // particle, m_i and m_w,i / m_i against the bypass masses and the body ratio, the inertial targets and the trajectories.
    let f = try gasFixture()
    try expect(f.registration.nozzleVertices == [93, 94, 95, 0, 1, 2], "round nozzle vertices \(f.registration.nozzleVertices)")
    func run(_ label: String, positions: [Vec2]?, velocities: [Vec2]?, ground: Ground?, frames: Int) throws -> String {
        let configuration = WorldConfiguration(boundaryDrag: .decision270, ground: ground)
        var worlds = [try mediumWorld(f, positions: positions, velocities: velocities, drag: true, knot: 1.0, configuration: configuration),
                      try mediumWorld(f, positions: positions, velocities: velocities, drag: true, knot: 1.0, perParticle: true, configuration: configuration)]
        let bypass = worlds[0].gas.cell(0)!
        try expect(bypass.distribution == nil && bypass.weightRatios == nil && worlds[1].gas.cell(0)!.distribution?.knotTriangles == 4,
                   "\(label): the default registration is the bypass; kappa_knot = 1 per particle has the 4 round knot triangles")
        var massRel = 0.0, ratioRel = 0.0, targetRel = 0.0, positionDiff = 0.0, displacement = 0.0
        let start = worlds[0].bodies[0].kernel.state.positions
        for frame in 0..<frames {
            let h = frameDt / 2.0
            // The per-particle target of the per-particle World against the Kernel's target with the body ratio on the same
            // state (relative to the step y - x0).
            let x0 = worlds[1].bodies[0].kernel.state.positions
            let yP = worlds[1].inertialTarget(body: 0, h: h, gravity: e1Gravity)
            let yK = worlds[1].bodies[0].kernel.globalInertialTarget(h: h, gravity: e1Gravity * worlds[1].weightRatio(body: 0))
            if frame > 0 {
                targetRel = max(targetRel, zip(yP, yK).reduce(0.0) { max($0, ($1.0 - $1.1).length) } / zip(yK, x0).reduce(0.0) { max($0, ($1.0 - $1.1).length) })
            }
            let steps = worlds.indices.map { worlds[$0].step(dt: frameDt, substeps: 2, gravity: e1Gravity) }
            try expect(steps.allSatisfy { $0.stopReason.isSuccess }, "\(label) frame \(frame): \(steps.map(\.stopReason))")
            try expect(steps[0].segments.allSatisfy { $0.medium == nil } && steps[1].segments.allSatisfy { $0.medium != nil }, "\(label): the medium record only on the per-particle path")
            massRel = max(massRel, maxRelative(inertialMasses(worlds[1]), inertialMasses(worlds[0])))
            let ratio = worlds[0].weightRatio(body: 0)
            ratioRel = max(ratioRel, worlds[1].gas.cell(0)!.weightRatios!.reduce(0.0) { max($0, abs($1 - ratio) / abs(ratio)) })
            let a = worlds[0].bodies[0].kernel.state.positions, b = worlds[1].bodies[0].kernel.state.positions
            positionDiff = max(positionDiff, zip(a, b).reduce(0.0) { max($0, ($1.0 - $1.1).length) })
            displacement = max(displacement, zip(a, start).reduce(0.0) { max($0, ($1.0 - $1.1).length) })
        }
        let positionRel = positionDiff / displacement
        try expect(massRel <= 1e-12 && ratioRel <= 1e-12 && targetRel <= 1e-12, "\(label): per-particle path vs bypass: masses \(massRel), ratios \(ratioRel), targets \(targetRel)")
        try expect(positionRel <= 1e-9, "\(label): trajectory difference \(positionDiff) m over displacement \(displacement) m (rel \(positionRel))")
        return "\(label): massRel=\(massRel) ratioRel=\(ratioRel) targetRel=\(targetRel) positionDiff=\(positionDiff) displacement=\(displacement) positionRel=\(positionRel)"
    }
    let normal = f.asset.materialPositions(for: .normal)
    let free = try run("W34-free", positions: nil, velocities: gasSwirl(normal), ground: nil, frames: 24)
    let lowest = normal.map(\.y).min()!
    let resting = normal.map { Vec2(x: $0.x, y: $0.y - lowest + 2.0 * hContact) }
    let d5 = try run("D5-knot", positions: resting, velocities: nil, ground: Ground(y: 0.0), frames: 60)
    print("E1 \(free) | \(d5)")
}

private func testE2BuoyancyAcceleration() throws {
    // Design E2: air, helium, carbon dioxide (and hydrogen) rounds with kappa_knot, zero drag, free space: the mass centroid
    // accelerates with g W / M of the 1.x formula (1e-12 relative; the per-particle sums equal W and M to 1e-12); helium and hydrogen rise, carbon dioxide is heavier than
    // air. The torque of the knot latex turns the bodies meanwhile (internal forces sum to zero).
    let f = try gasFixture()
    var lines: [String] = []
    var accelerations: [String: Double] = [:]
    for species in [WorldGasSpecies.air, .helium, .carbonDioxide, .hydrogen] {
        var world = try mediumWorld(f, drag: false, knot: e1Kappa, species: species)
        let first = world.step(dt: frameDt, substeps: 2, gravity: e1Gravity)
        try expect(first.stopReason.isSuccess, "\(species.id): \(first.stopReason)")
        let v1 = centroidVelocity(world.bodies[0].kernel.state), t1 = world.time
        let weights = world.weightMasses(body: 0), masses = inertialMasses(world)
        // Independent of the per-particle split: the 1.x formula W / M = (latex + n M_gas - rho V) / (latex + n M_gas + C_a rho V).
        let cell = world.gas.cell(0)!
        let whole = cell.registration.masses(moles: cell.moles, fill: cell.fill(moles: cell.moles), molarMass: species.molarMass, ambientDensity: WorldGasConstants.standardAirDensity)
        let expected = e1Gravity * (whole.weight / whole.inertial)
        try expect(abs(weights.reduce(0.0, +) - whole.weight) <= 1e-12 * abs(whole.weight) && abs(masses.reduce(0.0, +) - whole.inertial) <= 1e-12 * whole.inertial,
                   "\(species.id): per-particle sums \(weights.reduce(0.0, +)), \(masses.reduce(0.0, +)) vs the 1.x formula \(whole)")
        for frame in 0..<12 {
            let step = world.step(dt: frameDt, substeps: 2, gravity: e1Gravity)
            try expect(step.stopReason.isSuccess, "\(species.id) frame \(frame): \(step.stopReason)")
        }
        try expect(maxRelative(inertialMasses(world), masses) == 0.0, "\(species.id): constant masses while coasting")
        let a = (centroidVelocity(world.bodies[0].kernel.state) - v1) / (world.time - t1)
        let error = (a - expected).length / expected.length
        try expect(error <= 1e-12, "\(species.id): centroid acceleration \(a) vs g sum m_w / sum m = \(expected) (rel \(error))")
        accelerations[species.id] = a.y
        lines.append("\(species.id): a=\(a.y) expected=\(expected.y) rel=\(error) weight=\(weights.reduce(0.0, +)) inertia=\(masses.reduce(0.0, +))")
    }
    try expect(accelerations["helium"]! > 0.0 && accelerations["hydrogen"]! > accelerations["helium"]! && accelerations["air"]! < 0.0
               && accelerations["carbonDioxide"]! < accelerations["air"]!, "helium and hydrogen rise, CO2 sinks faster than air: \(accelerations)")
    print("E2 kappa=\(e1Kappa) " + lines.joined(separator: " | "))
}

private func testE3KnotDown() throws {
    // Design E3: a helium round starting with its knot horizontal (rotated +90 deg), kappa_knot > 1, product drag (BFD with the
    // rotation damping) and 271 on, gravity, 5 s: it turns knot-down and settles (angular velocity < 0.05 rad/s, knot within
    // 10 deg of straight down). Separately, the onset over the first 3 frames (speed still small, so drag hardly acts) must
    // be (zero drag, so only the weights act) the rigid-body angular acceleration sum r x m_w,i g / I (within 5%) and point
    // knot-down: with kappa_knot = 1 that torque is 0 and the BFD alone (the knot trailing the rise) would do the turning.
    let f = try gasFixture()
    let start = rotated(f.asset.materialPositions(for: .normal), by: 0.5 * Double.pi)
    var onsetWorld = try mediumWorld(f, positions: start, drag: false, knot: e1Kappa, species: .helium)
    let alpha = restAngularAcceleration(onsetWorld, gravity: e1Gravity)
    for frame in 0..<3 { let s = onsetWorld.step(dt: frameDt, substeps: 2, gravity: e1Gravity); try expect(s.stopReason.isSuccess, "onset frame \(frame): \(s.stopReason)") }
    let onset = WorldRetreatHoldTerm.rigidVelocities(onsetWorld.bodies[0].kernel.state).angular / onsetWorld.time
    let scan = ProcessInfo.processInfo.environment["P3E1_E3_SCAN"] == "1" // scan runs only: report kappa 1 without the onset criterion
    try expect(scan || alpha < 0.0 && onset < 0.0 && abs(onset - alpha) <= 0.05 * abs(alpha), "onset angular acceleration \(onset) vs sum r x m_w g / I = \(alpha) (clockwise brings the knot down)")
    // Scan runs only: P3E1_E3_DRAG270=1 replaces the product drag by the isotropic decision 270 drag (no weathervane).
    let isotropic = ProcessInfo.processInfo.environment["P3E1_E3_DRAG270"] == "1"
    var world = try mediumWorld(f, positions: start, drag: true, knot: e1Kappa, species: .helium,
                                configuration: isotropic ? WorldConfiguration(boundaryDrag: .decision270) : WorldConfiguration())
    for frame in 0..<3 { let s = world.step(dt: frameDt, substeps: 2, gravity: e1Gravity); try expect(s.stopReason.isSuccess, "frame \(frame): \(s.stopReason)") }
    var trace: [String] = []
    let frames = Int((5.0 / frameDt).rounded())
    for frame in 3..<frames {
        let s = world.step(dt: frameDt, substeps: 2, gravity: e1Gravity)
        try expect(s.stopReason.isSuccess, "frame \(frame): \(s.stopReason)")
        if (frame + 1) % 60 == 0 {
            let k = knotDown(world, f)
            trace.append(String(format: "%.1fs:%.1fdeg,%.3f", world.time, k.angle * 180.0 / Double.pi, WorldRetreatHoldTerm.rigidVelocities(world.bodies[0].kernel.state).angular))
        }
    }
    let k = knotDown(world, f)
    let omega = WorldRetreatHoldTerm.rigidVelocities(world.bodies[0].kernel.state).angular
    let rise = centroidVelocity(world.bodies[0].kernel.state)
    try expect(k.angle <= 10.0 * Double.pi / 180.0 && abs(omega) < 0.05, "after 5 s: knot \(k.angle * 180.0 / Double.pi) deg from down, omega \(omega) rad/s (trace \(trace))")
    print("E3 kappa=\(e1Kappa) knotTriangles=\(world.gas.cell(0)!.distribution?.knotTriangles ?? 0) alpha0=\(alpha) onset=\(onset) endAngleDeg=\(k.angle * 180.0 / Double.pi) endOmega=\(omega) riseVelocity=\(rise) trace=\(trace)")
}

private func testE4WaterTerminalVelocity() throws {
    // Design E4: an air round in water (environment channel, 0.5 s transition, then 1 s), decision 270 drag: the rise speed
    // of the mass centroid reaches sqrt(2 |M_w| g / (rho_w Cd A)) = sqrt(|M_w| g / C_w), C_w = C rho_w / rho_air, within 10%.
    let f = try gasFixture()
    var world = try mediumWorld(f, drag: true, knot: e1Kappa)
    world.enableEnvironment(gravity: e1Gravity)
    try world.setEnvironment(medium: .liquidWater, pressure: P3GasConstants.standardAtmosphere)
    var speeds: [Double] = []
    for frame in 0..<180 {
        let s = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(s.stopReason.isSuccess, "frame \(frame): \(s.stopReason)")
        try expect(s.segments.allSatisfy { $0.medium != nil && $0.medium!.gravity == e1Gravity }, "the channel's gravity, not the step argument")
        speeds.append(centroidVelocity(world.bodies[0].kernel.state).y)
    }
    let cell = world.gas.cell(0)!
    let weight = world.weightMasses(body: 0).reduce(0.0, +)
    let cWater = f.airDrag * WorldGasConstants.waterDensity / WorldGasConstants.standardAirDensity
    let terminal = (abs(weight) * e1Gravity.length / cWater).squareRoot()
    let measured = speeds.suffix(12).reduce(0.0, +) / 12.0
    try expect(weight < 0.0 && abs(measured - terminal) <= 0.1 * terminal && abs(world.bodies[0].kernel.parameters.airDragCoefficient - cWater) <= 1e-12 * cWater,
               "rise speed \(measured) vs terminal \(terminal) (M_w \(weight), C \(world.bodies[0].kernel.parameters.airDragCoefficient) vs \(cWater))")
    // A second construction order: the environment is already water when the gas is registered. Kernel's input C still
    // describes standard air, so the registration must not treat water density as that coefficient's reference density.
    let kernel = try assetKernel(f.asset, totalMass: f.inertial, airDrag: f.airDrag)
    var waterFirst = try World(bodies: [kernel], configuration: WorldConfiguration(boundaryDrag: .decision270), weightRatios: [f.ratio])
    var settings = WorldGasSettings()
    settings.ambientDensity = WorldGasConstants.waterDensity
    waterFirst.setGasSettings(settings)
    waterFirst.enableEnvironment(gravity: .zero)
    waterFirst.registerGas(body: 0, registration: f.registration, molePath: true, knotThickness: e1Kappa)
    let first = waterFirst.step(dt: frameDt, substeps: 1, gravity: .zero)
    try expect(first.stopReason.isSuccess, "water-first registration: \(first.stopReason)")
    let waterFirstC = waterFirst.bodies[0].kernel.parameters.airDragCoefficient
    try expect(abs(waterFirstC - cWater) <= 1e-12 * cWater, "water-first C \(waterFirstC) vs \(cWater)")
    print("E4 weightMass=\(weight) inertialMass=\(cell.inertialMass) dragC=\(cWater) waterFirstC=\(waterFirstC) terminal=\(terminal) measured=\(measured) rel=\((measured - terminal) / terminal) speedAt0.5s=\(speeds[59]) speedAt1.0s=\(speeds[119])")
}

private func testE5MediumSwitchMomentum() throws {
    // Design E5 with Q58 item 20: a round moving at 1 m/s (per-particle masses), zero gravity and zero drag, switched from
    // air to water (0.5 s transition, 0.6 s run) and back (0.6 s). Switching in: every piece conserves the total momentum
    // (1e-12 relative per frame: the per-particle v' = m0 v / m1 at the piece start and the solve), massAccretionLoss >= 0
    // and equals sum 1/2 m0 v^2 (1 - m0/m1) of the update, the speed falls as M0/M1; switching back: the update keeps every
    // particle velocity bitwise and the mechanical energy KE + Pi never grows (1e-12 relative per frame: the outflow row is
    // <= 0 and nothing else inputs energy), so the lighter masses cannot speed the ball up; massOutflowKinetic <= 0;
    // mediumChangeWork = 0 (p_env constant). The mass-weighted centroid speed is only reported: it may shift at 1e-7 when the
    // per-particle shrink reweights a velocity field that the non-uniform accretion left slightly non-uniform.
    let f = try gasFixture()
    var world = try mediumWorld(f, velocity: Vec2(x: 1.0, y: 0.0), drag: false, knot: e1Kappa)
    world.enableEnvironment(gravity: .zero)
    let m0 = inertialMasses(world).reduce(0.0, +)
    try world.setEnvironment(medium: .liquidWater, pressure: P3GasConstants.standardAtmosphere)
    var worstMomentum = 0.0, loss = 0.0, outflowIn = 0.0, speedGrowth = 0.0, outflow = 0.0, lossBack = 0.0, workAbs = 0.0, energyGrowth = 0.0
    for frame in 0..<144 {
        if frame == 72 { try world.setEnvironment(medium: .air, pressure: P3GasConstants.standardAtmosphere) }
        let p0 = momentumNow(world), speed0 = centroidVelocity(world.bodies[0].kernel.state).length
        let mechanical0 = kineticNow(world) + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        var probe = world
        let before = probe.bodies[0].kernel.state
        let (probeLoss, probeOutflow) = probe.applyGasMassUpdate()
        let after = probe.bodies[0].kernel.state
        var kineticBefore = 0.0, kineticAfter = 0.0, expectedLoss = 0.0, expectedOutflow = 0.0
        for i in before.positions.indices where before.inverseMasses[i] > 0.0 {
            let oldMass = 1.0 / before.inverseMasses[i], newMass = 1.0 / after.inverseMasses[i]
            let speed2 = before.velocities[i].lengthSquared
            kineticBefore += 0.5 * oldMass * speed2
            kineticAfter += 0.5 * newMass * after.velocities[i].lengthSquared
            if newMass > oldMass {
                expectedLoss += 0.5 * oldMass * speed2 * (1.0 - oldMass / newMass)
            } else if newMass < oldMass {
                expectedOutflow -= 0.5 * (oldMass - newMass) * speed2
            }
        }
        let balance = kineticBefore - kineticAfter - probeLoss + probeOutflow
        let tolerance = 1e-12 * kineticBefore
        try expect(abs(balance) <= tolerance && abs(probeLoss - expectedLoss) <= tolerance && abs(probeOutflow - expectedOutflow) <= tolerance,
                   "frame \(frame): mass rows must match particle kinetic energy; balance \(balance), loss \(probeLoss) vs \(expectedLoss), outflow \(probeOutflow) vs \(expectedOutflow)")
        if frame >= 72 { try expect(after.velocities == before.velocities, "frame \(frame): a shrinking update must keep the velocities") }
        let s = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(s.stopReason.isSuccess, "frame \(frame): \(s.stopReason)")
        for segment in s.segments {
            let gas = segment.gas!
            try expect(gas.massAccretionLoss >= 0.0 && gas.massOutflowKinetic <= 0.0, "frame \(frame): loss \(gas.massAccretionLoss), outflow \(gas.massOutflowKinetic)")
            workAbs = max(workAbs, abs(segment.medium!.mediumChangeWork))
            if frame < 72 { loss += gas.massAccretionLoss; outflowIn += gas.massOutflowKinetic } else { outflow += gas.massOutflowKinetic; lossBack += gas.massAccretionLoss }
        }
        let p1 = momentumNow(world), speed1 = centroidVelocity(world.bodies[0].kernel.state).length
        let mechanical1 = kineticNow(world) + world.storedEnergy(positions: world.bodies.map(\.kernel.state.positions))
        if frame < 72 { worstMomentum = max(worstMomentum, (p1 - p0).length / p0.length) } else {
            speedGrowth = max(speedGrowth, (speed1 - speed0) / speed0)
            energyGrowth = max(energyGrowth, (mechanical1 - mechanical0) / abs(mechanical0))
        }
    }
    let mWater = world.gas.cell(0)!.inertialMass // back in air at the end; the water masses from the channel's formula:
    try expect(worstMomentum <= 1e-12, "switching in: momentum must be conserved per frame, worst \(worstMomentum)")
    try expect(energyGrowth <= 1e-12 && outflow < 0.0, "switching back: KE + Pi must not grow (worst \(energyGrowth)), outflow \(outflow)")
    try expect(loss > 0.0 && workAbs == 0.0, "loss \(loss), |mediumChangeWork| \(workAbs)")
    print("E5 inertialAir=\(m0) inertialEnd=\(mWater) worstMomentumRel=\(worstMomentum) accretionLossIn=\(loss) outflowIn=\(outflowIn) outflowBack=\(outflow) accretionBack=\(lossBack) worstSpeedGrowthBack=\(speedGrowth) worstMechanicalGrowthBack=\(energyGrowth) finalSpeed=\(centroidVelocity(world.bodies[0].kernel.state).length)")
}

private func testED1ThrowComparison() throws {
    // Design ED1: an air round and a water-filled round (liquid volume 0.9 V_std registered with the gas, the P3-D1 mass
    // path; the liquid content itself is not a 2.x menu item, Q77) thrown horizontally at 2 m/s with gravity, decision 270
    // drag, 0.5 s: the air round slows fast (horizontal speed below 0.7 v0, horizontal distance more than 15% short of
    // v0 t), the water round stays on the parabola (horizontal distance within 15% of v0 t, vertical drop within 15% of
    // g t^2 / 2).
    let f = try gasFixture()
    let v0 = 2.0
    var readings: [(speed: Double, dx: Double, dy: Double)] = []
    for liquid in [0.0, 0.9 * f.registration.standardVolume] {
        var world = try mediumWorld(f, velocity: Vec2(x: v0, y: 0.0), drag: true, knot: e1Kappa, liquidVolume: liquid)
        let c0 = massCentroid(world.bodies[0].kernel.state).centroid
        for frame in 0..<60 {
            let s = world.step(dt: frameDt, substeps: 2, gravity: e1Gravity)
            try expect(s.stopReason.isSuccess, "liquid \(liquid) frame \(frame): \(s.stopReason)")
        }
        let c1 = massCentroid(world.bodies[0].kernel.state).centroid
        readings.append((centroidVelocity(world.bodies[0].kernel.state).x, c1.x - c0.x, c1.y - c0.y))
    }
    let t = 60.0 * frameDt
    let air = readings[0], water = readings[1]
    let airShort = 1.0 - air.dx / (v0 * t), waterShort = 1.0 - water.dx / (v0 * t), waterDrop = -water.dy / (0.5 * e1Gravity.length * t * t)
    try expect(air.speed < 0.7 * v0 && airShort > 0.15, "air round: speed \(air.speed), short by \(airShort)")
    try expect(abs(waterShort) < 0.15 && abs(waterDrop - 1.0) < 0.15, "water round: short by \(waterShort), drop ratio \(waterDrop)")
    print("ED1 t=\(t) air: vx=\(air.speed) dx=\(air.dx) short=\(airShort) dy=\(air.dy) | water: vx=\(water.speed) dx=\(water.dx) short=\(waterShort) dropRatio=\(waterDrop)")
}

private func testEM1PressureLedger() throws {
    // P3-E1 ledger: a resting round (drag and 271 on, zero gravity) while p_env falls from 1 atm to 90 kPa (0.5 s); over
    // frames 6 to 17 at 8, 16 and 32 substeps the one ledger (with mediumChangeWork = (dE/dp)(x1; n1, p1)(p1 - p0), design
    // 0.4 with decision 277) closes at first order and the row exceeds ten times the finest residual.
    let f = try gasFixture()
    var runs: [UnifiedLedger] = []
    for substeps in [8, 16, 32] {
        var world = try mediumWorld(f, drag: true, knot: e1Kappa)
        world.enableEnvironment(gravity: .zero)
        try world.setEnvironment(pressure: 90000.0)
        for _ in 0..<6 { _ = world.step(dt: frameDt, substeps: substeps, gravity: .zero) }
        runs.append(try unifiedLedgerRun(&world, frames: 6...17, substeps: substeps) { _, _ in })
    }
    let line = try expectUnifiedClosure("EM1", runs, matter: ["mediumChangeWork"])
    print("EM1 \(line)")
}

private func testEM2HoldTargetFollowsMass() throws {
    // P3-E1 with the P3-H follow-up: an active rigid-mode hold's target (V*, w*) at a variable-mass piece start. Uniform path
    // (kappa_knot = 1): growing by r gives (V*/r, w*/r) (1e-12), shrinking leaves it bitwise. Per-particle path: the target is
    // the refit of the per-particle rule on the rigid field (independent computation, 1e-12).
    let f = try gasFixture()
    let hold = WorldRetreatHoldState(start: 0.0, velocity: Vec2(x: 0.3, y: -0.1), angularVelocity: 0.5, reason: .squeeze)
    var lines: [String] = []
    for knot in [1.0, e1Kappa] {
        var world = try mediumWorld(f, drag: false, knot: knot, configuration: WorldConfiguration(boundaryDrag: .decision270))
        world.enableEnvironment(gravity: .zero)
        try world.setEnvironment(medium: .liquidWater, pressure: P3GasConstants.standardAtmosphere)
        _ = world.step(dt: frameDt, substeps: 1, gravity: .zero)
        for grow in [true, false] {
            if !grow { try world.setEnvironment(medium: .air, pressure: P3GasConstants.standardAtmosphere); _ = world.step(dt: frameDt, substeps: 1, gravity: .zero) }
            var probe = world
            probe.injectRetreatHold(hold, body: 0)
            let before = probe.bodies[0].kernel.state
            _ = probe.applyGasMassUpdate()
            let after = probe.bodies[0].kernel.state
            let moved = probe.retreat.holds[0]!
            // Independent refit.
            let m0 = before.inverseMasses.map { 1.0 / $0 }, m1 = after.inverseMasses.map { 1.0 / $0 }
            let mass0 = m0.reduce(0.0, +), c0 = zip(before.positions, m0).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / mass0
            let u = before.positions.indices.map { i -> Vec2 in
                let field = hold.velocity + (before.positions[i] - c0).perpendicularCCW * hold.angularVelocity
                return m1[i] > m0[i] ? field * (m0[i] / m1[i]) : field
            }
            let mass1 = m1.reduce(0.0, +), c1 = zip(before.positions, m1).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / mass1
            let v = zip(u, m1).reduce(Vec2.zero) { $0 + $1.0 * $1.1 } / mass1
            var inertia = 0.0, momentum = 0.0
            for i in u.indices { let r = before.positions[i] - c1; inertia += r.lengthSquared * m1[i]; momentum += Vec2.cross(r, u[i] - v) * m1[i] }
            let w = momentum / inertia
            let r = mass1 / mass0
            try expect((r > 1.0) == grow, "kappa \(knot): mass ratio \(r)")
            try expect((moved.velocity - v).length <= 1e-12 * v.length && abs(moved.angularVelocity - w) <= 1e-12 * abs(w), "kappa \(knot) grow \(grow): target \(moved) vs refit \(v), \(w)")
            if knot == 1.0 {
                if grow {
                    try expect((moved.velocity - hold.velocity / r).length <= 1e-12 * hold.velocity.length && abs(moved.angularVelocity - hold.angularVelocity / r) <= 1e-12 * hold.angularVelocity,
                               "uniform growth: V*/r, w*/r")
                } else {
                    try expect((moved.velocity - hold.velocity).length <= 1e-12 * hold.velocity.length && abs(moved.angularVelocity - hold.angularVelocity) <= 1e-12 * hold.angularVelocity, "uniform shrink keeps the target")
                }
            }
            lines.append("kappa=\(knot) grow=\(grow) r=\(r) V*=\(moved.velocity) w*=\(moved.angularVelocity)")
        }
    }
    print("EM2 " + lines.joined(separator: " | "))
}

private func testEM3EnvironmentScheduleAndSpecies() throws {
    // P3-E1 schedule and species: (a) with majorChangeTransitionDuration 0.2 s one command ramps rho_env, p_env and g together
    // over the effective 0.5 s (Q20, Q21): halfway at 0.25 s, the end value from 0.5 s; each piece's record has rho(t0),
    // p(t1), g(t1). (b) setGas(liquid water) and setNextGas(liquid water) throw liquidContentUnsupported and change nothing
    // (Q77); a custom gas and hydrogen take their molar mass (weight ratio of the 1.x formula at the next piece); a
    // non-positive molar mass throws.
    let f = try gasFixture()
    var settings = WorldGasSettings()
    settings.majorChangeTransitionDuration = 0.2
    var world = try mediumWorld(f, drag: true, knot: e1Kappa, settings: settings)
    world.enableEnvironment(gravity: e1Gravity)
    let target = WorldEnvironmentValue(density: 500.0, pressure: 50000.0, gravity: Vec2(x: 0.0, y: -4.0))
    try world.setEnvironment(density: target.density, pressure: target.pressure, gravity: target.gravity)
    let start = WorldEnvironmentValue(density: WorldGasConstants.standardAirDensity, pressure: P3GasConstants.standardAtmosphere, gravity: e1Gravity)
    let half = world.environment!.value(at: 0.25), end = world.environment!.value(at: 0.5), later = world.environment!.value(at: 0.9)
    try expect(abs(half.density - 0.5 * (start.density + target.density)) <= 1e-12 * target.density && abs(half.pressure - 0.5 * (start.pressure + target.pressure)) <= 1e-9
               && (half.gravity - (start.gravity + target.gravity) * 0.5).length <= 1e-12 && end == target && later == target,
               "effective 0.5 s ramp of all three channels: half \(half), end \(end)")
    var records: [WorldMediumRecord] = []
    for _ in 0..<3 {
        let t0 = world.inputTime
        let s = world.step(dt: frameDt, substeps: 2, gravity: .zero)
        try expect(s.stopReason.isSuccess, "\(s.stopReason)")
        for (k, segment) in s.segments.enumerated() {
            let a = t0 + Double(k) * frameDt / 2.0, b = a + frameDt / 2.0
            let r = segment.medium!
            try expect(abs(r.density - world.environment!.value(at: a).density) <= 1e-12 * r.density && abs(r.pressure - world.environment!.value(at: b).pressure) <= 1e-9
                       && (r.gravity - world.environment!.value(at: b).gravity).length <= 1e-12, "piece record rho(t0), p(t1), g(t1): \(r)")
            records.append(r)
        }
    }
    try expect(world.gas.cell(0)!.map.ambientPressure == world.environment!.value(at: world.inputTime).pressure, "the committed fill map is that of p_env at the input time")
    // (b) species
    let snapshot = stateSnapshot(world), cellBefore = world.gas.cell(0)!
    var rejected = [false, false]
    do { try world.setGas(.liquidWater, body: 0) } catch WorldGasCommandError.liquidContentUnsupported { rejected[0] = true }
    do { try world.setNextGas(.liquidWater) } catch WorldGasCommandError.liquidContentUnsupported { rejected[1] = true }
    let cellAfter = world.gas.cell(0)!
    try expect(rejected == [true, true] && stateSnapshot(world) == snapshot && cellAfter.molarMass == cellBefore.molarMass && cellAfter.speciesID == cellBefore.speciesID
               && world.gas.nextSpecies == .air, "liquid water content must be rejected and change nothing")
    var invalid = false
    do { try world.setGas(WorldGasSpecies(id: "bad", molarMass: 0.0), body: 0) } catch WorldGasCommandError.invalidMolarMass { invalid = true }
    try expect(invalid, "a zero molar mass must be rejected")
    var ratios: [String: Double] = [:]
    for species in [WorldGasSpecies(id: "custom", molarMass: 10.0e-3), .hydrogen] {
        var probe = try mediumWorld(f, drag: false, knot: e1Kappa)
        try probe.setGas(species, body: 0)
        _ = probe.step(dt: frameDt, substeps: 1, gravity: .zero)
        let cell = probe.gas.cell(0)!
        let expected = cell.registration.masses(moles: cell.moles, fill: cell.fill(moles: cell.moles), molarMass: species.molarMass, ambientDensity: WorldGasConstants.standardAirDensity)
        try expect(cell.speciesID == species.id && abs(cell.weightRatio - expected.weight / expected.inertial) <= 1e-12 * abs(cell.weightRatio), "\(species.id): weight ratio \(cell.weightRatio) vs \(expected.weight / expected.inertial)")
        ratios[species.id] = cell.weightRatio
    }
    print("EM3 half=\(half) end=\(end) records=\(records.count) firstRecord=\(records[0]) liquidRejected=\(rejected) ratios=\(ratios)")
}


@main
private enum WorldTestMain {
    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        // Accelerate's threaded sparse factorization is not bitwise reproducible run to run (W1 control); bitwise gates
        // therefore run single-threaded.
        setenv("VECLIB_MAXIMUM_THREADS", "1", 1)
        #if !GOLDEN_BASE
        let tests: [(String, () throws -> Void)] = [
            ("W1 single-body World equals Kernel", testW1SingleBodyWorldMatchesKernel),
            ("W2 generalized contact equals legacy evaluate", testW2GeneralizedContactMatchesLegacy),
            ("W3 exchange invariance", testW3ExchangeInvariance),
            ("W4 action-reaction", testW4ActionReaction),
            ("W5 finite differences and PSD projection", testW5FiniteDifferences),
            ("W6 scale oracle and pair modulus", testW6ScaleOracleAndPairModulus),
            ("W7 collinear split PE-PP cancellation", testW7CollinearSplitCancellation),
            ("W8 joint Schur equals dense solve", testW8JointSchurMatchesDense),
            ("W9 ground derivatives", testW9GroundDerivatives),
            ("W10 ground and flat wall scale", testW10GroundAndFlatWallScale),
            ("W11 initial legality", testW11InitialLegality),
            ("W12 island merge on Newton path overlap", testW12IslandMergeOnPathOverlap),
            ("W13 naive baseline cannot advance", testW13NaiveBaselineCannotAdvance),
            ("W14 seed properties", testW14SeedProperties),
            ("W15 sustained wall push", testW15SustainedPush),
            ("W16 atomic seed failure", testW16AtomicSeedFailure),
            ("W17 relative CCD tunneling", testW17RelativeCCDTunneling),
            ("W18 keyframe inside a segment", testW18KeyframeInsideSegment),
            ("W19 hole ring in the world CCD", testW19HoleRingCCD),
            ("W20 external quadrature arc-length weights", testW20QuadratureWeights),
            ("W21 acceptance checks reject", testW21AcceptanceChecks),
            ("W22 seed triangle check and successful split", testW22SeedTriangleAndSplit),
            ("W23 two-body seed, split, polyline-certified unsplit segment and post-Newton atomicity", testW23TwoBodySeedAtomicitySplit),
            ("W24 ground seed constraint", testW24GroundSeed),
            ("W25 seed projection mass metric and fixed particles", testW25SeedProjectionMetric),
            ("W26 dissipation ledger under refinement", testW26LedgerRefinement),
            ("W27 window circumscribed polygon", testW27WindowPolygon),
            ("W28 window SDF broad phase", testW28WindowBroadPhase),
            ("W29 window corner barrier on an edge midpoint", testW29WindowCornerBarrier),
            ("W30 window corner pushes an edge midpoint", testW30WindowCornerPush),
            ("W31 window resize nodes, weights and re-split", testW31WindowResizeGeometry),
            ("W32 window resize work ledger against E(x,W(t))", testW32WindowResizeWorkLedger),
            ("W33 window resize step with re-split events", testW33WindowResizeStep),
            ("W34 weight and inertia are separate", testW34WeightAndInertia),
            ("W35 deferred admission of a window without a legal history", testW35DeferredWindowAdmission),
            ("W36 a hole ring pushes a legal body in the hole", testW36HoleRingPushesInnerBody),
            ("W37 polyline certificate for a slide past a convex corner", testW37PolylineCertificate),
            ("W38 path work along the certified path", testW38CertifiedPathWork),
            ("W39 input channels and frame-start commands", testW39InputChannels),
            ("W40 ramp without commands equals the zero-order hold", testW40RampWithoutCommandsEqualsHold),
            ("W41 ramp split consistency of grab target and fill", testW41RampSplitConsistency),
            ("W42 input time atomicity and split accumulation", testW42InputTimeAtomicity),
            ("W43 end-point input work and ledger closure", testW43InputLedger),
            ("W44 dampingRate guard", testW44DampingRateGuard),
            ("W45 grab events and zero-order hold in the input ledger", testW45GrabEventLedger),
            ("W46 hash-free pattern builder and pattern cache", testW46PatternBuilderAndCache),
            ("W47 pattern cache and accepted-assembly reuse in the World", testW47CacheAndReuseInWorld),
            ("W48 CCD broad-phase margin and tie order", testW48CCDBroadPhaseMargin),
            ("W49 diagnostics off leave the state bitwise unchanged", testW49DiagnosticsOff),
            ("W50 assembly, pattern, solves and CCD bitwise against 1098087, scenario against d17857b", testW50BitwiseAgainstBase),
            ("W51 diagnostics off on the rejection, split, polyline, window and merge paths", testW51DiagnosticsOffOnAllPaths),
            ("G1 hand terms in the World: closed form, derivatives, kinks, rows and coefficients", testG1HandDerivativesInWorld),
            ("G2 hand impulse per piece", testG2HandImpulse),
            ("G3 release continuity", testG3ReleaseContinuity),
            ("G4 hand force caps against a wall", testG4ForceCap),
            ("G5 relative hand damping in uniform motion", testG5RelativeDamping),
            ("G6 move is a uniform field", testG6MoveField),
            ("G7 hand target split consistency", testG7HandSplitConsistency),
            ("G8 hand ledger: events, moves and closure", testG8HandLedger),
            ("G9 pinned grab interface and hand diagnostics off", testG9PinnedAndDiagnostics),
            ("W52 F1 friction frames, derivatives and ledger in the World", testW52FrictionFrameDerivatives),
            ("W53 F2 friction Galilean invariance", testW53FrictionGalilean),
            ("W54 F4 static creep and sliding on the ground", testW54FrictionCreepAndSliding),
            ("W55 FD1s a moving window carries a block (sliding at mu g, then no slip) and rolls a disc", testW55WindowCarriesBlock),
            ("W56 F5 zero friction is bitwise the frictionless World", testW56FrictionOffIsBitwise),
            ("W57 friction frame order, seed and deferred pairs", testW57FrictionFramesPieceRules),
            ("W59 a converged friction piece ends at a stationary point of the objective frozen at x0", testW59ConvergedPieceIsFrozenStationaryPoint),
            ("W60 slip-state prediction passes on a constructed island", testW60SlipStatePredictionPasses),
            ("W61 rounding-floor convergence in the treble max landing", testW61RoundingFloorConvergence),
            ("C1 different layers do not interact", testC1LayersDoNotInteract),
            ("C2 body pair deferral, separation and admission", testC2BodyPairDeferral),
            ("C3 exclusion releases the pair potential", testC3ExclusionReleases),
            ("C7 separation potential in the World: closed form, derivatives, rows", testC7SeparationPotentialInWorld),
            ("C8 excluded and deferred pairs stay out of CCD, acceptance and stored energy", testC8ExcludedAndDeferredPairsStayOut),
            ("C9 transition ledger: closed forms and closure", testC9TransitionLedger),
            ("C10 transition order, atomicity and all-normal regression", testC10OrderAtomicityAndRegression),
            ("C11 removing filter", testC11RemovingFilter),
            ("C12 CD1 separation energy precondition", testC12SeparationEnergyPrecondition),
            ("GS1a gas body without input is bitwise the bypass", testGS1aGasBypass),
            ("GS1b gas body on the n and Phi path matches the bypass", testGS1bGasMolePath),
            ("GS3 gas moles conservation", testGS3GasConservation),
            ("GS5 gas rate channel split consistency", testGS5GasSplitConsistency),
            ("GS6 gas registration against the 1.x construction", testGS6GasRegistration),
            ("GS7 fixed standard and limit moles", testGS7GasFixedStandard),
            ("GS8 gas input work end-point rule", testGS8GasInputWork),
            ("GS9 gas readings", testGS9GasReadings),
            ("GS10 gas input shaping", testGS10GasInputShaping),
            ("GS11 knot events", testGS11GasKnotEvents),
            ("GS12 variable mass update", testGS12GasVariableMass),
            ("GS13 gas energy ledger", testGS13GasLedger),
            ("GS14 liquid occupancy of the gas commands", testGS14GasLiquidOccupancy),
            ("GS15 gravity factor W(n)/M(n) of a mole-path body", testGS15GasGravityFactor),
            ("GS16 failed and split gas pieces", testGS16GasFailedAndSplitPiece),
            ("GS17 recovery overlap with toStandard against 1.x", testGS17GasRecoveryOverlap1x),
            ("W62 friction frames only on admitted pairs", testW62FrictionOnlyOnAdmittedPairs),
            ("W63 separation potential and friction on one body pair", testW63SeparationAndFrictionOnOnePair),
            ("W64 friction with grab and move in one ledger", testW64FrictionWithHandsLedger),
            ("W65 gas mass update and friction frozen at the piece start", testW65GasMassUpdateWithFrozenFriction),
            ("W66 piece-start order of gas input, pair transitions and friction frames", testW66PieceStartOrder),
            ("W67 one ledger over the rows of friction, hands, pair states and gas", testW67UnifiedLedger),
            ("BM8 boundary drag structure, pattern and end-point implicit speed", testBM8Structure),
            ("BM1 boundary drag derivatives and closed forms", testBM1FormDragDerivatives),
            ("BM2 boundary drag static zero", testBM2StaticZero),
            ("BM3 boundary drag dissipation and ledger", testBM3Dissipation),
            ("BM4 boundary drag translation total against decision 270", testBM4TranslationTotal),
            ("BM5 boundary drag invariance", testBM5Invariance),
            ("BM6 boundary drag oddness and no rectification", testBM6OddNoRectification),
            ("BM7 boundary drag holes", testBM7Holes),
            ("BM9 boundary drag translation torque", testBM9TranslationTorque),
            ("BM11 boundary drag windward semantics and outward normals", testBM11WindwardSemantics),
            ("BM12 boundary drag deflated, max and fold", testBM12DeflatedMaxFold),
            ("BM13 low-speed linear term derivatives", testBM13LinearDerivatives),
            ("BM14 low-speed terms dissipation and ledger", testBM14LowSpeedLedger),
            ("BM15 linear term translation identity and rotation damping", testBM15LinearTranslationRotation),
            ("BM16 low-speed terms invariance, rest and structure", testBM16LowSpeedStructure),
            ("BM22 rigid-rotation drag", testBM22RigidRotationDrag),
            ("BM23 World boundary drag defaults", testBM23WorldDefaults),
            ("BM17 orientation angle, derivatives and invariance", testBM17OrientationAngle),
            ("BM18 orientation Huber rows and coefficients", testBM18OrientationRowsAndCoefficients),
            ("BM19 orientation ledger", testBM19OrientationLedger),
            ("BM20 rotation allowed leaves everything bitwise", testBM20AllowedBitwise),
            ("BM21 orientation rebase and degeneracy", testBM21DegenerateRebase),
            ("W68 boundary drag with friction: rolling resistance on the ground", testW68BoundaryDragWithFriction),
            ("W69 boundary drag with the gas variable mass", testW69BoundaryDragWithGasMass),
            ("W70 boundary drag with layers and pair states", testW70BoundaryDragWithLayers),
            ("W71 orientation hold with friction and hands in one ledger", testW71OrientationHoldWithFrictionAndHands),
            ("W72 piece-start order with the rotation settings and the boundary drag", testW72PieceStartOrderWithBoundaryDrag),
            ("W73 orientation hold rebased on the gas variable mass", testW73OrientationHoldFollowsGasMass),
            ("NB1 squeeze splits instead of committing unconverged", testNB1SqueezeSplitsInsteadOfCommittingUnconverged),
            ("NB2 cap leaves solves within the budget bitwise", testNB2CapLeavesSolvesWithinTheBudgetBitwise),
            ("NB3 rebound converges under the cap", testNB3ReboundConvergesUnderTheCap),
            ("NB4 outer work bookkeeping", testNB4OuterWorkBookkeeping),
            ("NB5 ledger without unconverged gain", testNB5LedgerWithoutUnconvergedGain),
            ("NB6 frozen exhausted island with the diagnostic on and off", testNB6FrozenExhaustedIsland),
            ("H2 layer atomicity, failed pieces, splits, seeded draws and commands", testH2LayerAtomicity),
            ("HD1 squeeze retreat, recovery behind, dwell-limited return and H3 switch energy", testHD1SqueezeRetreatAndReturn),
            ("HD2 slider 100 slides out without retreat", testHD2NoRetreatAtSlider100),
            ("HD3 slider 0 retreats 0.16 s after the first opposed contact", testHD3SliderZero),
            ("HD4 narrow slit and the free span", testHD4NarrowSlit),
            ("HD5 window separation pushes an inserted window's ball out", testHD5WindowSeparationPushesOut),
            ("HD6 cover retreat of an unsqueezed covered ball (Q64, HX2) and its return", testHD6CoverRetreatQ64),
            ("C13 stacked rejoin under gravity separates with the drive (C4)", testC13StackedRejoinSeparates),
            ("C14 contained pair progresses with the drive (C5)", testC14ContainmentProgresses),
            ("C15 separation drive terms and ledger", testC15SeparationDriveTerms),
            ("C16 window separation terms and moving-window ledger", testC16WindowSeparationTerms),
            ("HF1 free reference form posed by the 1.x rest-frame fit", testHF1FreeShapePose),
            ("HD7 rigid-mode hold after a retreat (Q77)", testHD7RigidModeHold),
            ("HD8 rigid-mode hold on the round (review F1)", testHD8RoundHold),
            ("E1 per-particle masses reduce to the weight ratio (kappa 1)", testE1PerParticleMassRegression),
            ("E2 buoyancy acceleration of air, helium, CO2", testE2BuoyancyAcceleration),
            ("E3 helium round turns knot-down", testE3KnotDown),
            ("E4 terminal rise speed in water", testE4WaterTerminalVelocity),
            ("E5 medium switch conserves momentum in, keeps velocity out", testE5MediumSwitchMomentum),
            ("ED1 throw: air slows, water stays parabolic", testED1ThrowComparison),
            ("EM1 environment pressure ledger", testEM1PressureLedger),
            ("EM2 hold target follows the variable mass", testEM2HoldTargetFollowsMass),
            ("EM3 environment schedule and content species", testEM3EnvironmentScheduleAndSpecies),
        ]
        #else
        // -D GOLDEN_BASE: compiled against the base sources, prints the W50 hashes (the other gates need the new API).
        let tests: [(String, () throws -> Void)] = [("W50 base hashes", testW50BitwiseAgainstBase)]
        #endif
        var failures = 0
        // WORLD_TESTS_ONLY="W47 W51" runs only the gates with these ids (single-gate self tests; the full run leaves it unset).
        let only = ProcessInfo.processInfo.environment["WORLD_TESTS_ONLY"].map { Set($0.split(separator: " ").map(String.init)) }
        let selected = only.map { ids in tests.filter { ids.contains(String($0.0.split(separator: " ")[0])) } } ?? tests
        for (name, test) in selected {
            do {
                try test()
                print("PASS \(name)")
            } catch {
                failures += 1
                print("FAIL \(name): \(error)")
            }
        }
        print("RESULT passed=\(selected.count - failures) failed=\(failures) total=\(selected.count)")
        if failures > 0 { exit(1) }
    }
}

// MARK: Verbatim decision 266 oracle
// Byte-for-byte copy of `enum BoundaryIntegratedContact` from Kernel.swift at 57206f6 (lines 1299-1558), renamed only.
enum LegacyBoundaryIntegratedContact {
    private struct Edge {
        let a: Int
        let b: Int
    }

    private struct Differential {
        let particles: [Int]
        let distance: Double
        let gradient: [Double]
        let hessian: [[Double]]
    }

    private struct ActiveEdge {
        let differential: Differential
    }

    private struct Correction {
        let vertex: Int
        let first: Int
        let second: Int
        let differential: Differential
    }

    static func referenceWeights(restPositions: [Vec2], rings: [Ring], particleCount: Int) -> [Double] {
        var weights = Array(repeating: 0.0, count: particleCount)
        for ring in rings {
            for local in ring.indices.indices {
                let vertex = ring.indices[local]
                let previous = ring.indices[(local + ring.indices.count - 1) % ring.indices.count]
                let next = ring.indices[(local + 1) % ring.indices.count]
                weights[vertex] = 0.5 * ((restPositions[vertex] - restPositions[previous]).length + (restPositions[next] - restPositions[vertex]).length)
            }
        }
        return weights
    }

    private static func pointPoint(_ q: Int, _ v: Int, positions: [Vec2]) -> Differential? {
        let delta = positions[q] - positions[v]
        let d = delta.length
        guard d > 0.0 else { return nil }
        let normal = delta / d
        let j = [normal.x, normal.y, -normal.x, -normal.y]
        var h = Array(repeating: Array(repeating: 0.0, count: 4), count: 4)
        let nx = [normal.x, normal.y]
        for i in 0..<4 {
            for k in 0..<4 {
                let sign = (i < 2 ? 1.0 : -1.0) * (k < 2 ? 1.0 : -1.0)
                h[i][k] = sign * ((i % 2 == k % 2 ? 1.0 : 0.0) - nx[i % 2] * nx[k % 2]) / d
            }
        }
        return Differential(particles: [q, v], distance: d, gradient: j, hessian: h)
    }

    private static func pointEdge(_ q: Int, _ edge: Edge, value: PointEdgeDistanceEvaluation, positions: [Vec2]) -> Differential? {
        if value.edgeParameter == 0.0 { return pointPoint(q, edge.a, positions: positions) }
        if value.edgeParameter == 1.0 { return pointPoint(q, edge.b, positions: positions) }
        let delta = positions[edge.b] - positions[edge.a]
        let length = delta.length
        let tangent = delta / length
        let normal = value.normal
        let t = value.edgeParameter
        let j = [value.vertexGradient.x, value.vertexGradient.y, value.edge0Gradient.x, value.edge0Gradient.y, value.edge1Gradient.x, value.edge1Gradient.y]
        let a = [tangent, -tangent * (1.0 - t), -tangent * t]
        let b = [Vec2.zero, -normal, normal]
        let av = a.flatMap { [$0.x, $0.y] }
        let bv = b.flatMap { [$0.x, $0.y] }
        var h = Array(repeating: Array(repeating: 0.0, count: 6), count: 6)
        for i in 0..<6 {
            for k in 0..<6 {
                h[i][k] = -(av[i] * bv[k] + bv[i] * av[k]) / length - value.distance * bv[i] * bv[k] / (length * length)
            }
        }
        return Differential(particles: [q, edge.a, edge.b], distance: value.distance, gradient: j, hessian: h)
    }

    private static func eigenpairs(_ source: [[Double]]) -> (values: [Double], vectors: [[Double]]) {
        let n = source.count
        var a = source
        var vectors = Array(repeating: Array(repeating: 0.0, count: n), count: n)
        for i in 0..<n { vectors[i][i] = 1.0 }
        let scale = source.flatMap { $0 }.reduce(0.0) { max($0, abs($1)) }
        let tolerance = 32.0 * Double.ulpOfOne * Double(n) * scale
        for _ in 0..<(50 * n * n) {
            var p = 0
            var q = 0
            var largest = 0.0
            for i in 0..<n {
                for k in (i + 1)..<n where abs(a[i][k]) > largest {
                    largest = abs(a[i][k])
                    p = i
                    q = k
                }
            }
            if largest <= tolerance { break }
            let tau = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
            let t = (tau >= 0.0 ? 1.0 : -1.0) / (abs(tau) + sqrt(1.0 + tau * tau))
            let c = 1.0 / sqrt(1.0 + t * t)
            let s = t * c
            let apq = a[p][q]
            a[p][p] -= t * apq
            a[q][q] += t * apq
            a[p][q] = 0.0
            a[q][p] = 0.0
            for k in 0..<n where k != p && k != q {
                let kp = a[k][p]
                let kq = a[k][q]
                a[k][p] = c * kp - s * kq
                a[p][k] = a[k][p]
                a[k][q] = s * kp + c * kq
                a[q][k] = a[k][q]
            }
            for k in 0..<n {
                let vp = vectors[k][p]
                let vq = vectors[k][q]
                vectors[k][p] = c * vp - s * vq
                vectors[k][q] = s * vp + c * vq
            }
        }
        return ((0..<n).map { a[$0][$0] }, vectors)
    }

    static func evaluate(
        positions: [Vec2], restPositions: [Vec2], rings: [Ring],
        shearModulusMu2D: Double, dofByParticle: [Int], dofCount: Int,
        sourceVertices: [Int]? = nil
    ) -> BoundaryIntegratedContribution {
        var result = BoundaryIntegratedContribution(
            energy: 0.0, gradient: Array(repeating: 0.0, count: dofCount),
            baseGradient: Array(repeating: 0.0, count: dofCount), rows: []
        )
        let weights = referenceWeights(restPositions: restPositions, rings: rings, particleCount: positions.count)
        var edges: [Edge] = []
        var incoming = Array(repeating: -1, count: positions.count)
        var outgoing = Array(repeating: -1, count: positions.count)
        var vertices: [Int] = []
        for ring in rings {
            for local in ring.indices.indices {
                let a = ring.indices[local]
                let b = ring.indices[(local + 1) % ring.indices.count]
                let edgeID = edges.count
                edges.append(Edge(a: a, b: b))
                outgoing[a] = edgeID
                incoming[b] = edgeID
                vertices.append(a)
            }
        }
        let h = SelfContactBarrier.activationDistance
        for q in sourceVertices ?? vertices {
            let kappa = shearModulusMu2D * weights[q] / (2.0 * h)
            var active: [ActiveEdge] = []
            var activeByEdge: [Int: Int] = [:]
            for edgeID in edges.indices {
                let edge = edges[edgeID]
                if edge.a == q || edge.b == q { continue }
                guard let distance = SelfContactBarrier.pointEdgeDistance(vertex: positions[q], edge0: positions[edge.a], edge1: positions[edge.b]) else {
                    result.energy = .infinity
                    return result
                }
                if distance.distance >= h { continue }
                guard let differential = pointEdge(q, edge, value: distance, positions: positions) else {
                    result.energy = .infinity
                    return result
                }
                activeByEdge[edgeID] = active.count
                active.append(ActiveEdge(differential: differential))
            }
            if active.isEmpty { continue }
            var parent = Array(active.indices)
            func root(_ index: Int) -> Int {
                var current = index
                while parent[current] != current { current = parent[current] }
                return current
            }
            var corrections: [Correction] = []
            for v in vertices {
                guard let first = activeByEdge[incoming[v]], let second = activeByEdge[outgoing[v]] else { continue }
                let distance = (positions[q] - positions[v]).length
                guard distance > 0.0 else {
                    result.energy = .infinity
                    return result
                }
                if distance >= h { continue }
                guard let differential = pointPoint(q, v, positions: positions) else {
                    result.energy = .infinity
                    return result
                }
                corrections.append(Correction(vertex: v, first: first, second: second, differential: differential))
                parent[root(second)] = root(first)
            }
            var groups: [Int: [Int]] = [:]
            for index in active.indices { groups[root(index), default: []].append(index) }
            for group in groups.values {
                let groupSet = Set(group)
                let groupCorrections = corrections.filter { groupSet.contains($0.first) }
                var cancelledEdges: Set<Int> = []
                var remainingCorrections: [Correction] = []
                for correction in groupCorrections {
                    let endpoint = [correction.first, correction.second].first { index in
                        !cancelledEdges.contains(index)
                            && active[index].differential.particles.count == 2
                            && active[index].differential.particles[1] == correction.vertex
                    }
                    if let endpoint { cancelledEdges.insert(endpoint) }
                    else { remainingCorrections.append(correction) }
                }
                let positive = group.filter { !cancelledEdges.contains($0) }.map { active[$0].differential }
                let signed = positive.map { ($0, 1.0) } + remainingCorrections.map { ($0.differential, -1.0) }
                let freeDofs = Array(Set(signed.flatMap { differential, _ in
                    differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : []
                    }
                })).sorted()
                let localByGlobal = Dictionary(uniqueKeysWithValues: freeDofs.enumerated().map { ($0.element, $0.offset) })
                var g = Array(repeating: 0.0, count: freeDofs.count)
                var matrix = Array(repeating: Array(repeating: 0.0, count: freeDofs.count), count: freeDofs.count)
                for (differential, sign) in signed {
                    let barrier = SelfContactBarrier.evaluate(distance: differential.distance, stiffnessKappa: kappa)
                    result.energy += sign * barrier.energy
                    let localDofs = differential.particles.flatMap { particle -> [Int] in
                        let base = dofByParticle[particle]
                        return base >= 0 ? [base, base + 1] : [-1, -1]
                    }
                    for i in localDofs.indices {
                        guard let localI = localByGlobal[localDofs[i]] else { continue }
                        g[localI] += sign * barrier.firstDerivative * differential.gradient[i]
                        for j in localDofs.indices {
                            guard let localJ = localByGlobal[localDofs[j]] else { continue }
                            matrix[localI][localJ] += sign * (
                                barrier.secondDerivative * differential.gradient[i] * differential.gradient[j]
                                    + barrier.firstDerivative * differential.hessian[i][j]
                            )
                        }
                    }
                }
                for (local, dof) in freeDofs.enumerated() { result.gradient[dof] += g[local] }
                if freeDofs.isEmpty { continue }
                let spectrum = eigenpairs(matrix)
                let magnitude = spectrum.values.reduce(0.0) { max($0, abs($1)) }
                let eigenTolerance = 32.0 * Double.ulpOfOne * Double(freeDofs.count) * magnitude
                for column in spectrum.values.indices {
                    let vector = spectrum.vectors.map { $0[column] }
                    let coefficient = zip(vector, g).reduce(0.0) { $0 + $1.0 * $1.1 }
                    if spectrum.values[column] > eigenTolerance {
                        result.rows.append(BoundaryIntegratedSpectralRow(
                            secondDerivative: spectrum.values[column], firstDerivative: coefficient,
                            dofs: freeDofs, values: vector
                        ))
                    } else {
                        for (local, dof) in freeDofs.enumerated() {
                            result.baseGradient[dof] += coefficient * vector[local]
                        }
                    }
                }
            }
        }
        return result
    }
}
